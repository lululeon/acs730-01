# Lab 7

Instructions for this section will be provided in class and on Blackboard when we reach it.

Put your work for Lab 7 in this folder.

---

## Helper scripts

LLM-assisted
evidence gathering after create-cluster.sh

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

Github runner install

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

had to do: `sudo dnf install -y libicu krb5-libs openssl-libs zlib` otherwise svc.sh was not found
then: `cd ~/actions-runner` and `./config.sh` then:

```sh
# still in ~/actions-runner
ls -l svc.sh

sudo ./svc.sh install ec2-user
sudo ./svc.sh start
sudo ./svc.sh status
``` 

