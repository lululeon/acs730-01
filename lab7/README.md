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
