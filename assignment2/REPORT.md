# Report

## Introduction

This repo deploys the same web app via 2 paths:

- (i) an ansible playbook that converges freshly launched ec2 instances (plain Amazon Linux 2023) to the required web server profile, run by the GitHub Actions pipeline right after `terraform apply`, and
- (ii) a direct launch of "baked instances" from a packer-built golden AMI, baked from the same ansible role.

Both paths end up serving the same page; its "Provisioning method" line says which path built it.

## Comparison and Recommendation

Both timings were measured between the same two clock positions: from `aws ec2 run-instances` returning, to the first `curl` that gets HTTP 200 (see `evidence/boot-to-ready-ansible.txt` and `evidence/boot-to-ready-golden.txt`).

The converge-on-boot took **75s**, whereas the golden AMI path took only **20s**. The extra 55s is the converge itself: SSM registration, the dnf install of nginx, the templates and the service start (7 changed tasks).

On the other hand, the Packer build itself took **6 min 9s (369s)**, from line 75 of packer-build.txt where it says *"Build 'golden-web.amazon-ebs.web' finished after 6 minutes 9 seconds"*. So the time didn't vanish, it moved: it's paid once per build instead of on every launch. At 55s saved per launch, one build pays for itself after about 7 launches of that same image.

Other factors to consider:
- **Patching a running fleet**: with converge, I just re-run the playbook against the running hosts - a few minutes. With the golden AMI, I'd have to rebuild (~6 min) and then replace every instance.
- **Upstream package changes**: converge installs whatever nginx is current at boot, so servers launched on different days can quietly end up different. The golden AMI freezes what was baked, so every instance is identical - but they all go stale together until the next rebuild.
- **App changes**: every change to the role means a new 369s build before anything can launch. If the app changes daily, that cost is paid daily, and it only pays off if each image gets launched ~7+ times.

Recommendation:
- **Autoscaling group**: golden AMI. Scale-outs happen under load, which is exactly when 20s vs 75s matters, and the same image gets launched many times, so the build cost is spread thin.
- **A handful of long-lived servers**: converge. They're launched rarely, so launch speed barely matters, and patching in place beats rebuilding and replacing.

## Conclusion
For this web app I'd go with the golden AMI. It's a stateless web server, which is the kind of thing that ends up in an autoscaling group, where a large fleet of instances might be needed suddenly and time to launch becomes important. The catch is that a baked image doesn't patch itself, so I'd rebuild it on a schedule (and on any security patch) instead of letting it go stale. Since Packer bakes from the same ansible role, nothing is lost: the role stays the single source of truth, and I can still converge running servers in place if an urgent fix can't wait for a rebuild.

---

# Miscellaneous notes

## Grader notes

- **tfsec warning**: tfsec warning fired on local machine; skipped on ec2 workstation (not installed). It flags 2 CRITICAL findings in `terraform/main.tf`: ingress `0.0.0.0/0` on port 80 (line 21) and egress `0.0.0.0/0` (line 29). Both are on purpose: port 80 is the public web server (the only inbound rule; no port 22), and egress is needed for the SSM agent (how ansible connects) and dnf package downloads.
- **Packer** opened port 22 to `0.0.0.0/0` on its **temporary** build security group. The deployed servers never had port 22 open, and packer build security group was deleted when the build finished.
- **Build phase**: I noticed, and then deleted, some unneeded files and rebuilt the role-tree.txt file with `tree --noreport -a ansible/roles | tee evidence/role-tree.txt`. So the build ran from commit `dc03e97`, but later changes to the ansible role removed only unused scaffolding; no material deleterious or additive changes, so the rest of the stack was not affected.
- "**No instance Ids or IPs in the repo**": this is taken to mean no hard-coded hosts or IP addresses relied on by CICD. IPs and instance ids in logs, notes, evidence presumed ok; grader should be aware if mass grep-ing.


## Apply

The manual apply in github actions:
![start apply](evidence/start-apply.png)

success:
![pipeline run](evidence/pipeline-run.png)

## Measure timings

### confirming the golden ami exists

```sh
export AWS_REGION=us-east-1
SG_ID=sg-026ad8fbccaa40ad1
BASE_AMI=ami-000d209a4fc9822c4
GOLDEN_AMI=ami-0500554b31de10a74
aws ec2 describe-images --image-ids "$GOLDEN_AMI" \
  --query 'Images[0].[State,BlockDeviceMappings[0].Ebs.SnapshotId]' --output text
```

measurement scripts (ran from assignment2 folder)

### get the ansible converge time

LLM-assisted script:

```sh
cd ..   # now in assignment2/

IID=$(aws ec2 run-instances --image-id "$BASE_AMI" --instance-type t3.micro \
  --security-group-ids "$SG_ID" --iam-instance-profile Name=LabInstanceProfile \
  --metadata-options HttpEndpoint=enabled,HttpTokens=required,HttpPutResponseHopLimit=2 \
  --block-device-mappings 'DeviceName=/dev/xvda,Ebs={VolumeSize=8,VolumeType=gp3,Encrypted=true}' \
  --tag-specifications 'ResourceType=instance,Tags=[{Key=Name,Value=acs730-assn2-timing-ansible},{Key=Project,Value=acs730},{Key=Assignment,Value=assignment2},{Key=Role,Value=web}]' \
  --query 'Instances[0].InstanceId' --output text)
START=$(date +%s)
echo "ANSIBLE_IID=$IID START=$START"

aws ec2 wait instance-running --instance-ids "$IID"
IP=$(aws ec2 describe-instances --instance-ids "$IID" \
  --query 'Reservations[0].Instances[0].PublicIpAddress' --output text)
bash ./scripts/boot-to-ready.sh ansible-converge "$IP" "$START" > /tmp/bta-ansible.out &
POLL=$!

cd ansible
for i in $(seq 1 60); do
  ansible -i inventory/ "$IID" -m ansible.builtin.ping >/dev/null 2>&1 && break
  sleep 5
done
ansible-playbook -i inventory/ site.yml -l "$IID" | tee /tmp/converge-timing.log
wait $POLL
cd ..
cat /tmp/bta-ansible.out
```

yields: `ANSIBLE_IID=i-0e31a79925c82bbb5 START=1796356979`
and `ansible-converge: 75 seconds`

### get the golden ami time

LLM-assisted script:

```sh
GIID=$(aws ec2 run-instances --image-id "$GOLDEN_AMI" --instance-type t3.micro \
  --security-group-ids "$SG_ID" --iam-instance-profile Name=LabInstanceProfile \
  --metadata-options HttpEndpoint=enabled,HttpTokens=required,HttpPutResponseHopLimit=2 \
  --block-device-mappings 'DeviceName=/dev/xvda,Ebs={VolumeSize=8,VolumeType=gp3,Encrypted=true}' \
  --tag-specifications 'ResourceType=instance,Tags=[{Key=Name,Value=acs730-assn2-timing-golden},{Key=Project,Value=acs730},{Key=Assignment,Value=assignment2},{Key=Role,Value=golden-timing}]' \
  --query 'Instances[0].InstanceId' --output text)
GSTART=$(date +%s)
echo "GOLDEN_IID=$GIID START=$GSTART"
aws ec2 wait instance-running --instance-ids "$GIID"
GIP=$(aws ec2 describe-instances --instance-ids "$GIID" \
  --query 'Reservations[0].Instances[0].PublicIpAddress' --output text)
bash ./scripts/boot-to-ready.sh golden-ami "$GIP" "$GSTART" > /tmp/bta-golden.out
PAGE=$(curl -fsS -m 5 "http://${GIP}/" | grep -o 'Provisioning method: [a-z-]*')
{
  echo "Path: golden AMI (${GOLDEN_AMI}, baked by Packer from the same 'webserver' role; no configuration at boot)"
  echo "Clock start: date +%s taken immediately after 'aws ec2 run-instances' returned (epoch ${GSTART}, $(date -u -d @${GSTART} +%FT%TZ))"
  echo "Clock stop: first 'curl -fsS http://<public-ip>/' returning HTTP 200 (scripts/boot-to-ready.sh, 1 s poll)"
  echo "Inside the clock: launch, boot, nginx start from the baked image"
  echo "Page served: ${PAGE}"
  cat /tmp/bta-golden.out
} | tee evidence/boot-to-ready-golden.txt
aws ec2 terminate-instances --instance-ids "$GIID" \
  --query 'TerminatingInstances[0].CurrentState.Name' --output text
```

yields:

```
GOLDEN_IID=i-00611c672930ed3fc START=1796357588
Path: golden AMI (ami-0500554b31de10a74, baked by Packer from the same 'webserver' role; no configuration at boot)
Clock start: date +%s taken immediately after 'aws ec2 run-instances' returned (epoch 1796357588, 2026-12-04T04:13:08Z)
Clock stop: first 'curl -fsS http://<public-ip>/' returning HTTP 200 (scripts/boot-to-ready.sh, 1 s poll)
Inside the clock: launch, boot, nginx start from the baked image
Page served: Provisioning method: golden-ami
golden-ami: 20 seconds
shutting-down
```

## teardown

Part 1 - infra

```sh
{
  echo "=== Before teardown: $(date -u +%FT%TZ) ==="
  echo "--- S3 state key ---"
  aws s3 ls s3://acs730-tfstate-946258861229-946258861229-us-east-1-an/assignment2/
  echo "--- terraform state list ---"
  (cd terraform && terraform state list)
  echo
  echo "=== terraform destroy ==="
  (cd terraform && terraform destroy -input=false -auto-approve -no-color)
  echo
  echo "=== After destroy ==="
  (cd terraform && echo "state entries: $(terraform state list | wc -l)")
} 2>&1 | tee evidence/teardown.txt
```

Part 2 - golden ami snapshot + image

```sh
cd ~/acs730-01/assignment2
{
  echo
  echo "=== Golden AMI teardown: $(date -u +%FT%TZ) ==="
  aws ec2 deregister-image --image-id "$GOLDEN_AMI" && echo "deregistered ${GOLDEN_AMI}"
  aws ec2 delete-snapshot --snapshot-id snap-09111e20fac74544e && echo "deleted snap-09111e20fac74544e"
  echo "--- owned AMIs remaining (blank = none) ---"
  aws ec2 describe-images --owners self --query 'Images[].ImageId' --output text
  echo "--- owned snapshots remaining (blank = none) ---"
  aws ec2 describe-snapshots --owner-ids self --query 'Snapshots[].SnapshotId' --output text
} 2>&1 | tee -a evidence/teardown.txt
```
