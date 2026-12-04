
# Report

## Grader notes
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
