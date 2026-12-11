# Lab 7 — Kubernetes and CI/CD to kind

## Required questions

### 1. Pinned tool versions

This lab uses:
- **kubectl v1.31.1**
- **kind v0.24.0**
- **kubeconform v0.8.0**.
Versions are pinned so that all 3 stay aligned. An unpinned kubectl against ven a different minor version can produce skew warnings and API calls that do not exist; pinning makes actions deterministic / reproducible.

### 2. Why kind on the EC2 workstation (not EKS)

The Learner Lab budget is **$50 for the entire term**. An EKS control plane (although it is allowed in the account) apparently bills approx **$0.10/hour** (~**$72/month**) whether or not workloads are running. kind runs the cluster as Docker containers (cheap!) on the workstation we already pay for; the only spike in costs is for the instance size (t3.large while working).

### 3. What a label selector does

A label selector is how Kubernetes objects find pods. The Deployment's `selector.matchLabels` must match `template.metadata.labels` so it owns its pods. The Service's `selector` is a separate matcher that decides which pod IPs appear in Endpoints. If they disagree, you can see pods created forever with no Ready replicas, or Endpoints stuck at `<none>` while curl requests hang because the service hasn't found any pods that can actually serve traffic (even though many have been created).

### 4. Why a GitHub-hosted runner cannot deploy to this cluster

Github can't reach into a private network. The _kind_ (kubernetes-in-docker) API server listens on loopback inside a Docker container on the EC2 workstation with no public address + no DNS name so it can't be reached from outside. So:
- `lab7-ci.yml` works on `ubuntu-latest` because it only **validates files with kubeconform**; that's it - it doesn't try to talk to the cluster. But:
- `lab7-deploy.yml` needs a **self-hosted** runner on the workstation, i.e. running on Docker and kind.

### 5. Self-hosted runner risk (and residual risk)

A self-hosted runner executes the workflow from the triggering commit on this machine as `ec2-user`, with the instance profile and local kubeconfigs. On a public repo, a `pull_request` trigger would let a fork run arbitrary code with those credentials - which, even if limited to deployment actions, could massively disrupt a production environment.

**Mitigations applied:**:
- `lab7-deploy.yml` triggers on **push to `main` only** (no `pull_request`);
- fork PR workflows were set to **Require approval for all external contributors**
- deploy uses the scoped `lab7-deployer` ServiceAccount (not cluster-admin); runner removed at end of lab.

**Residual risk:**:
- Anyone who can push to `main` (you, or anyone with your GitHub credentials) still gets arbitrary code execution on the workstation as `ec2-user` with LabRole and docker group membership—effectively root on that box. The mitigations shrink _who_ can trigger a run and _how_; they do not shrink _what_ a triggered run can do. A stronger control would be an ephemeral runner or a dedicated throwaway host that is not also the course workstation.

---

## Personal Notes

<details>
<summary>Personal Notes</summary>

### How to recreate from nothing

From the repository root on the workstation:

```bash
./lab7/scripts/create-cluster.sh v1
```

That deletes any existing `acs730` kind cluster, creates one from `lab7/kind-cluster.yaml` (NodePort **30080** mapped to loopback), builds and `kind load`s `acs730-lab4:v1`, applies `namespace.yaml` **alone** first (because `kubectl apply -f lab7/k8s/` walks files alphabetically and would hit Deployment before Namespace), then applies the rest of `lab7/k8s/`, waits for the Deployment rollout, and runs `mint-deployer-kubeconfig.sh` when present.

### Image tag and kind load

The Deployment uses a real tag (`v1`, later `sha-<12>` from CI). A floating `latest` makes “which code is running?” and rollback ambiguous. `kind load` is required because the image lives in the workstation Docker daemon; the kind node has its own containerd store and there is no registry here. Before load, pods sat in `ErrImagePull` / `ImagePullBackOff`.

### Service type

The Service is **NodePort** on **30080**, matching the kind `extraPortMappings`. On kind, `type: LoadBalancer` creates a Service that sits with `EXTERNAL-IP` `<pending>` forever—there is no cloud provider to allocate one.

### Scaling

`week09-scaling.txt` shows READY **2/2** before and **4/4** after scaling to four replicas (four pods listed). Deleting pods does not leave zero pods: the ReplicaSet recreates them to match the declared replica count. Scaled back to 2 for later rollouts.

### Deployer ServiceAccount (`kubectl auth can-i`)

From `week10-auth-can-i.txt` (scoped kubeconfig `~/.kube/lab7-deployer.conf`):

| Check | Result |
|-------|--------|
| patch deployments in `lab7` | yes |
| delete deployments in `lab7` | no |
| get secrets in `lab7` | no |
| create namespaces | no |
| delete nodes | no |

The Role can write ConfigMaps (deploys change config) and cannot read Secrets. Pods still get `APP_TOKEN` because `secretKeyRef` is resolved by the kubelet on the node, under its own identity—not by the identity that patched the Deployment.

### Why `kubectl rollout status` is its own step

`kubectl set image` returns success as soon as the API accepts the edit. It does not mean pods became Ready. A separate `rollout status --timeout=120s` step blocks until the new ReplicaSet is available (or exits non-zero on timeout), which fails the job. Without that gate, the broken-probe deploy would have reported green while new pods stayed 0/1 (`week10-deploy-red.png` / `.txt`).

### Rollback

The deliberate break set readiness to `/not-a-real-path`. `lab7-deploy` failed on Wait for the rollout; old pods kept serving `/healthz`. A single `rollout undo` only stepped back one revision—still broken—because `kubectl apply` of the bad manifest and `set image` had each created a bad revision. Undo to an earlier revision (`--to-revision=1`) restored `/healthz` (`week10-rollout-undo.txt`). The cluster fix does not change git: `main` still had the bad path until a follow-up commit restored `/healthz` and the next deploy went green.

### Experiments

#### Experiment 1 — Rollout gate with a bad readiness probe

**Predict:** Changing readiness to a non-existent path would leave new pods at 0/1; `rollout status` would time out and fail the job; old pods would keep serving.

**Observed:** New pods stuck Ready 0/1; job failed only on Wait for the rollout; `/healthz` still answered from the previous ReplicaSet. Without that step, apply/set image alone would have left the pipeline green.

#### Experiment 2 — One undo is not always enough after apply + set image

**Predict:** `kubectl rollout undo` returns to the previous healthy template immediately.

**Observed:** One undo landed on the revision created by applying the broken `deployment.yaml` (still `/not-a-real-path`), then hit progress deadline. Undo `--to-revision=1` restored `/healthz`. Lesson: each pipeline step that changes the pod template is a revision; rollback may need to skip more than one.

---

### Helper scripts (notes)

LLM-assisted evidence gathering after create-cluster.sh:

```sh
{ date; curl -i http://localhost:30080/; echo; \
  curl -s http://localhost:30080/healthz; } | tee lab7/evidence/week09-app-response.txt

kubectl -n lab7 get deployment,svc,endpoints,pods -o wide \
  | tee lab7/evidence/week09-kubectl-get-all.txt

{ echo "=== before ==="; kubectl -n lab7 get deployment acs730-lab4; \
  kubectl -n lab7 get pods -l app=acs730-lab4; \
  echo "=== scaling to 4 ==="; \
  kubectl -n lab7 scale deployment/acs730-lab4 --replicas=4; \
  kubectl -n lab7 rollout status deployment/acs730-lab4 --timeout=120s; \
  echo "=== after ==="; kubectl -n lab7 get deployment acs730-lab4; \
  kubectl -n lab7 get pods -l app=acs730-lab4 -o wide; } \
  | tee lab7/evidence/week09-scaling.txt

kubectl -n lab7 scale deployment/acs730-lab4 --replicas=2
```

Github runner install:

```sh
gh auth status
REPO="$(gh repo view --json nameWithOwner --jq .nameWithOwner)" && echo "$REPO"

mkdir -p ~/actions-runner && cd ~/actions-runner
URL="$(gh api repos/$REPO/actions/runners/downloads \
  --jq '.[] | select(.os=="linux" and .architecture=="x64") | .download_url')"
curl -sSfL -o runner.tar.gz "$URL" && tar xzf runner.tar.gz

TOKEN="$(gh api -X POST repos/$REPO/actions/runners/registration-token --jq .token)"
./config.sh --url "https://github.com/$REPO" --token "$TOKEN" \
  --name acs730-workstation --labels self-hosted,linux,x64 \
  --unattended --replace
```

Had to install ICU deps (`sudo dnf install -y libicu …` / `sudo ./bin/installdependencies.sh`); `svc.sh` appears only after a successful `config.sh`. Then:

```sh
cd ~/actions-runner
sudo ./svc.sh install ec2-user
sudo ./svc.sh start
sudo ./svc.sh status
```

</details>