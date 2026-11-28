# ShopLite DevOps Capstone (`DEVOPS-CAP-601`): Complete Personal AWS & WSL2 Dry-Run Guide

**Single Authoritative Execution Guide** — Covers local Docker validation (Q1–Q2), Personal AWS non-root IAM setup, Pure SSM infrastructure via Terraform + Ansible (Q3–Q4), automated CI/CD to ECR + ArgoCD GitOps (Q5 & Q7), LGTM Observability + Grafana `/grafana/` verification (Q6), Chaos RCA (Q8), Cost Budget, and Zero-Bill automated teardown.

---

## 1. Estimated AWS Cost Budget & Zero-Bill Policy (`ap-southeast-1`)

The core Kubernetes nodes (`t3.medium`), NAT Gateway, and ALB are billed hourly and are **not** included in the AWS 12-month Free Tier (unless covered by promotional credits on a newly registered AWS account).

| Resource | Specification | Rate (`ap-southeast-1`) | 4-Hour Dry Run Estimate | Post-Teardown Ongoing Cost |
|---|---|---|---|---|
| **3x EC2 Instances** | `t3.medium` (1 Control Plane + 2 Workers, 6 vCPU total) | `~$0.046/hr` each (`~$0.14/hr` total) | `~$0.56` | `$0.00` |
| **1x NAT Gateway** | Single-AZ NAT + data transfer | `$0.045/hr` + `$0.045/GB` | `~$0.18 + ~$0.15 data` | `$0.00` |
| **1x Application Load Balancer** | Public HTTP/80 ALB | `~$0.025/hr` | `~$0.10` | `$0.00` |
| **EBS `gp3` Storage** | 3x 30 GB root + 2x 10 GB worker data (110 GB total) | `~$0.096/GB-month` | `< $0.02` | `$0.00` |
| **ECR + S3 State/SSM + DynamoDB** | 3 ECR repos, tiny tfstate, on-demand lock table | Pay-per-use / Free Tier | `< $0.02` | `$0.00` |
| **Total Estimate** | **Full End-to-End Dry Run (3–4 Hours)** | **`~$0.21/hr`** | **`~$0.85 – $1.25 USD`** | **`$0.00 / month`** |

- **Budget Guard:** Terraform automatically provisions `aws_budgets_budget.cost_guard` (`limit_amount = "20"` USD, customizable in `terraform/terraform.tfvars` via `alert_email`).
- **Quota Pre-Check:** Verify in AWS Console → **Service Quotas → Amazon EC2 → Running On-Demand Standard (A, C, D, H, I, M, R, T, Z) instances** that `ap-southeast-1` allows at least **6 vCPUs**.

---

## 2. Personal AWS Non-Root IAM User & GitHub Secrets Setup

Never generate Access Keys on the AWS Root User (`root`), and never run day-to-day CLI operations as Linux `root` (`sudo -i`). Use a dedicated non-root IAM user just like enterprise/Poridhi workflows.

### 2.1 Create IAM User & Access Key
1. Open **AWS Console → IAM → Users → Create user** (e.g., `shoplite-devops`, **do not** enable console root privileges beyond testing).
2. Under **Permissions options → Attach policies directly**, attach `AdministratorAccess` (for full capstone testing across VPC, EC2, ELB, ECR, IAM, S3, DynamoDB, SSM, and Budgets), then create the user.
3. Open `shoplite-devops` → **Security credentials → Create access key → Command Line Interface (CLI)** → confirm and save:
   - `AWS_ACCESS_KEY_ID` (`AKIA...`)
   - `AWS_SECRET_ACCESS_KEY`

### 2.2 Configure GitHub Repository Secrets (`shoplite-app`)
Open `https://github.com/mchowlader/shoplite-app/settings/secrets/actions`:
- **Recommended (Q7.1a Keyless OIDC):** Enable `enable_github_oidc = true` in `terraform/terraform.tfvars`, run `terraform apply`, and set:
  - `AWS_ROLE_ARN`: `<output github_actions_role_arn>` (`arn:aws:iam::<ACCOUNT_ID>:role/shoplite-github-actions-role-dev`)
  - `GITOPS_PAT`: GitHub Personal Access Token with `Contents: Read and Write` scope on `mchowlader/shoplite-gitops`.
  - Delete `AWS_ACCESS_KEY_ID` / `AWS_SECRET_ACCESS_KEY` / `AWS_SESSION_TOKEN` when using OIDC so static keys are not needed.
- *(Fallback if OIDC is restricted in sandbox)*: Set `AWS_ACCESS_KEY_ID`, `AWS_SECRET_ACCESS_KEY`, and `AWS_SESSION_TOKEN` (only for temporary STS `ASIA...` keys) instead of `AWS_ROLE_ARN`.

> **Security Standard After Dry Run:** Once testing finishes and `cleanup-backend.sh` reports zero resources, go to **IAM → Users → `shoplite-devops` → Security credentials** and **Deactivate/Delete** the `AKIA...` access key (or delete the temporary test user).

---

## 3. WSL2 Prerequisites & Pure SSM Verification

All CLI tools must run as your normal WSL2 user (`mithun`), never inside `sudo -i`.

### 3.1 Verified Baseline vs Pure SSM Additions
On WSL2 (`Ubuntu 26.04 LTS`, `x86_64`), ensure `session-manager-plugin` and `python3-boto3` are installed so Ansible `amazon.aws.aws_ssm` and `aws ssm start-session` work with **zero SSH keys or open Port 22**:

```bash
# Install AWS Session Manager Plugin & boto3 for Pure SSM mode (Ubuntu x86_64)
curl -fsSL "https://s3.amazonaws.com/session-manager-downloads/plugin/latest/ubuntu_64bit/session-manager-plugin.deb" -o /tmp/ssm-plugin.deb && \
sudo dpkg -i /tmp/ssm-plugin.deb && \
rm -f /tmp/ssm-plugin.deb && \
sudo apt-get update && sudo apt-get install -y python3-boto3
```

### 3.2 Configure Personal AWS CLI in WSL2
```bash
aws configure
# AWS Access Key ID: <AKIA...>
# AWS Secret Access Key: <secret>
# Default region name: ap-southeast-1
# Default output format: json

aws sts get-caller-identity
session-manager-plugin --version
```

---

## 4. Assessment Repository Structure (Section 2.1 Compliance, Zero Duplicates)

Both repositories follow the exact `DEVOPS-CAP-601` structure without duplicate manifests or conflicting configs:

- **`shoplite-app/`**
  - `services/{web,catalog-api,order-worker}/`: App source, multi-stage non-root Dockerfiles (`<150 MB`), JSON logging with active OTel `trace_id`, fault-injection flags, Prometheus metrics.
  - `docker-compose.yml`, `Makefile`, `scripts/smoke-test.sh`: Q1–Q2 local stack (`make up && make smoke`).
  - `linux/{sshd_config,systemd/,firewall/,evidence/}`: Q3 canonical hardening configs (referenced directly by Ansible — zero copies).
  - `terraform/modules/{network,compute,alb,ecr}/` + `bootstrap-backend.sh` + `cleanup-backend.sh`: Q4 IaC with Pure SSM (`enable_ssh_bastion=false`) and Bastion fallback (`enable_ssh_bastion=true`).
  - `ansible/{ansible.cfg,site.yml,playbook.yml,cluster-init.yml,run-ansible.sh,roles/}`: Q3 + Q4.g automation.
  - `helm/shoplite/`: Q5 single Helm chart (Probes, HPA, PDB, NetworkPolicy, non-root, Ingress, optional Canary Rollout).
  - `monitoring/{alert-rules,dashboards,grafana,loki,prometheus,runbooks,tempo,kustomization.yaml}`: Q6 LGTM stack, Kustomize ConfigMaps, and alert rules.
  - `.github/workflows/app-ci.yml`: Q7 PR validation + main CI/CD (Hadolint, Pytest, Helm lint, Trivy CRITICAL fail, ECR push, `shoplite-gitops` SHA bump).
  - `scripts/{smoke-test.sh,load-test.py,verify-workloads.py}`, `docs/`: Local smoke test, Q8 load generator, architecture SVG, and RCA template.
- **`shoplite-gitops/`**
  - `apps/root-app.yaml`: Pure GitOps ArgoCD App-of-Apps entrypoint.
  - `apps/argocd-applications/{shoplite-dev.yaml,shoplite-prod.yaml,monitoring-*.yaml}`: Declarative ArgoCD Applications for ShopLite Dev/Prod and the entire LGTM observability stack.
  - `envs/{dev,prod}/values.yaml`: Environment overrides updated by CI without ever running `kubectl apply` inside GitHub Actions.

---

## 5. End-to-End Automated Dry-Run Execution (Pure SSM Default)

### Step 1: Local Q1–Q2 Verification (Zero AWS Cost)
```bash
cd "/mnt/d/MCH/DevOps/DevOpsPractices/Final Capstone Assessment/shoplite-app"
make up && make smoke
make down
```
*(Expected: `ALL SMOKE TESTS PASSED`, matching `trace_id` across `catalog-api` and `order-worker`, containers removed cleanly.)*

### Step 2: Provision AWS Infrastructure & OIDC Role (Terraform — Pure SSM Mode)
```bash
cd "/mnt/d/MCH/DevOps/DevOpsPractices/Final Capstone Assessment/shoplite-app/terraform"
cp -n terraform.tfvars.example terraform.tfvars   # Set alert_email & enable_github_oidc = true

./bootstrap-backend.sh
terraform init -backend-config=backend.hcl -reconfigure
terraform plan -out=tfplan
terraform apply tfplan
```
**What happens automatically (Pure SSM default `enable_ssh_bastion=false`):**
- Control plane and both workers boot inside **private subnets** with **zero public IPs** and **no Port 22 open**.
- Terraform provisions the ALB, 3 ECR repositories, two 10 GB `gp3` worker EBS volumes, an ephemeral S3 SSM staging bucket (`force_destroy = true`), GitHub Actions OIDC IAM Role (`github_actions_role_arn`), and generates `../ansible/inventory/hosts.ini` configured for `amazon.aws.aws_ssm`.

*(Sandbox fallback only: if an environment blocks SSM endpoints, create `shoplite-key.pem`, run `terraform plan -var="enable_ssh_bastion=true" -out=tfplan && terraform apply tfplan`.)*

### Step 3: Enable Keyless OIDC, Run PR Pipeline & Merge to `main` (Q7 Automation)
1. Configure GitHub Secrets on `mchowlader/shoplite-app` (replace temporary static IAM keys with OIDC Role ARN, and keep `GITOPS_PAT` for cross-repo pushes):
   ```bash
   ROLE_ARN=$(terraform -chdir="/mnt/d/MCH/DevOps/DevOpsPractices/Final Capstone Assessment/shoplite-app/terraform" output -raw github_actions_role_arn)
   gh -R mchowlader/shoplite-app secret set AWS_ROLE_ARN --body "$ROLE_ARN"
   gh -R mchowlader/shoplite-app secret delete AWS_ACCESS_KEY_ID || true
   gh -R mchowlader/shoplite-app secret delete AWS_SECRET_ACCESS_KEY || true
   ```
   *(Note: Keep `GITOPS_PAT` in `shoplite-app` Secrets for `gitops-bump`. ArgoCD pulls both public GitHub repos via HTTPS with no PAT needed, and Ansible generates `shoplite-db-secret` directly in Kubernetes out-of-band so `DB_PASSWORD` in GitHub Secrets is unnecessary.)*
2. Push `shoplite-gitops` updates to `main`, then push `shoplite-app` changes to `dev` and open a Pull Request targeting `main`:
   - **PR (`dev` → `main`):** Triggers `lint-and-test`, Docker build + Trivy scan, and read-only `terraform-plan` comment on the PR (Q7.1b).
   - **Merge PR to `main`:** Triggers Q7.1(a) via keyless OIDC (`AWS_ROLE_ARN`), pushes `sha-<7-char>` images to ECR, and updates `shoplite-gitops` (`envs/dev/values.yaml` and `envs/prod/values.yaml`).
- **Wait until the GitHub Actions `main` workflow completes green before Step 4.**

### Step 4: Bootstrap OS, Q3 Hardening, Kubernetes, Ingress & ArgoCD (Standard `ansible-playbook` over SSM)
Verify all 3 private EC2 nodes report `Online` in AWS SSM, run syntax/diff checks, and execute `site.yml`:
```bash
cd "/mnt/d/MCH/DevOps/DevOpsPractices/Final Capstone Assessment/shoplite-app/ansible"

# 1. Confirm SSM registration on all 3 nodes (wait ~60s after terraform apply if needed)
aws ssm describe-instance-information --region ap-southeast-1 \
  --query "InstanceInformationList[].[InstanceId,PingStatus]" --output table

# 2. Standard syntax & dry-run check before applying
ansible-playbook -i inventory/hosts.ini site.yml --syntax-check
ansible-playbook -i inventory/hosts.ini playbook.yml --check --diff

# 3. Apply full cluster configuration & Kubernetes bootstrap
ansible-playbook -i inventory/hosts.ini site.yml
```
- `site.yml` (`playbook.yml` + `cluster-init.yml`) runs over AWS SSM—zero manual SSH required.
- Automatically configures `deploy`/`ops`, `setfacl`, `sshd`, UFW, `shoplite-backup.timer`, `containerd`, `kubelet` ECR credential provider, `kubeadm`, Calico CNI, `metrics-server`, 10 GB EBS mounts (`/var/lib/shoplite-storage`), `ingress-nginx` DaemonSet, `local-path` StorageClass, `shoplite-db-secret` (out-of-band), ArgoCD, Argo Rollouts, and bootstraps the ArgoCD App-of-Apps (`root-app.yaml`) from `shoplite-gitops`.

### Step 5: Verify Declarative ArgoCD Sync & Live Endpoints via SSM
ArgoCD automatically deploys `shoplite-dev`, `kube-prometheus-stack`, `loki`, `promtail`, `tempo`, and `monitoring-config` directly from Git (no Control-Plane `git clone` or bash deploy scripts needed). Open an AWS SSM session on Control Plane to check pod/sync status and print the ArgoCD initial admin password:
```bash
aws ssm start-session --target "$(terraform -chdir=../terraform output -raw control_plane_id)" --region ap-southeast-1
```
Inside Control Plane (`sudo -iu ubuntu`):
```bash
kubectl get applications -n argocd
kubectl get pods -n shoplite-dev
kubectl get pods -n monitoring
kubectl -n argocd get secret argocd-initial-admin-secret -o jsonpath='{.data.password}' | base64 -d; echo
```
*(If updating an already-provisioned cluster, bootstrap once with `kubectl apply -f https://raw.githubusercontent.com/mchowlader/shoplite-gitops/main/apps/root-app.yaml`.)*

---

## 6. Grafana URL, Login Troubleshooting & Assessment Checkpoints

### 6.1 Grafana Access & Why Login Loops Happen Behind ALB
- **Live Grafana URL:** `http://<ALB-DNS>/grafana/` (include the trailing `/`, login: `admin` / `admin`).
- **Poridhi Requirement:** Question 6 deploys Grafana inside the `monitoring` namespace so reviewers can correlate Metrics → Logs (`trace_id`) → Tempo Traces in `< 2 minutes`. It does not restrict you to a single URL path; exposing `/grafana/` via `ingress-nginx` behind the ALB is the standard seamless entry point.
- **Why Grafana Previously Stuck After Login (Fixed):**
  1. `kube-prometheus-stack-values.yaml` used `root_url: "%(protocol)s://%(domain)s/grafana/"` without overriding default `domain=localhost` or HTTP cookie flags, causing Grafana 11 login redirects/CSRF cookies to fail on `http://<ALB-DNS>/grafana/`.
  2. **Applied Fix:** `kube-prometheus-stack-values.yaml` sets `enforce_domain: false`, `root_url: "/grafana/"`, `serve_from_sub_path: true`, `cookie_secure: false`, and `cookie_samesite: lax` (verified live over dynamic ALB `Host` header), while `grafana-ingress.yaml` increases `proxy-buffer-size: "16k"`.
  3. Always open `http://<ALB-DNS>/grafana/` in a clean/incognito tab so stale `/` or `localhost` session cookies don't conflict.
  4. **Direct SSM Port-Forward Fallback (zero ingress dependency):** From WSL2, run `kubectl` port-forward via SSM (`AWS-StartPortForwardingSessionToRemoteHost` or inside SSM session) if ever needed for debugging.

### 6.2 Live Verification Checklist (Q5, Q6, Q7, Q8)
1. **Q5 Browser Order Flow:** Open `http://<ALB-DNS>/` → place an order → confirm status transitions `PENDING` → `PROCESSING` → `COMPLETED`.
2. **Q6 LGTM Correlation in Grafana (`http://<ALB-DNS>/grafana/`):**
   - Open **Dashboards → ShopLite - Golden Signals** (confirm p50/p95/p99 latency, RPS, 5xx rate, pod CPU/RAM, queue depth, worker replicas, created vs processed orders).
   - Click an **Exemplar** on latency → jumps directly to **Tempo** waterfall trace (`catalog-api -> redis -> order-worker -> postgres`) → click **Logs for this span** to view matching **Loki** JSON logs by `trace_id`.
3. **Q7 CI/CD Push-to-Browser & Self-Heal:**
   - Change the title in `services/web/index.html`, push to `shoplite-app` `main`, wait for CI to bump `shoplite-gitops/envs/dev/values.yaml`, then refresh `http://<ALB-DNS>/` (auto-synced by ArgoCD without running `kubectl apply`).
   - Run `kubectl scale deployment -n shoplite-dev shoplite-frontend --replicas=3` and watch ArgoCD revert it back to `1`.
4. **Q8 Chaos & RCA (`prod` namespace `shoplite`):**
   - Switch ALB Ingress declaratively via GitOps commit: set `ingress.enabled: false` in `shoplite-gitops/envs/dev/values.yaml` and `ingress.enabled: true` in `shoplite-gitops/envs/prod/values.yaml`, then sync `shoplite-prod` from ArgoCD UI/CLI so `shoplite` namespace serves `http://<ALB-DNS>/`.
   - Enable one chaos flag in `shoplite-gitops/envs/prod/values.yaml` (`latencyMs: "2000"`, `errorRate: "0.2"`, `memoryLeak: "true"`, or `slowDb: "true"`), run load (`python3 ~/shoplite-app/scripts/load-test.py --url http://<ALB-DNS> --rps 25 --duration 900`), trace exclusively in Grafana → Loki → Tempo, revert commit, and update `docs/RCA-INCIDENT-REPORT.md`.

---

## 7. Zero-Bill Automated Teardown (Must Run Immediately After Testing)

Exit the Control Plane SSM session (`exit` twice back to WSL2 `mithun@PTSL-Mithun`), then execute both teardown commands:

```bash
cd "/mnt/d/MCH/DevOps/DevOpsPractices/Final Capstone Assessment/shoplite-app/terraform"

# 1. Review destroy plan and destroy VPC, EC2, EBS volumes, ALB, NAT Gateway, EIP, ECR repos, SSM S3 bucket, OIDC & Budget
terraform plan -destroy -out=destroy.tfplan
terraform apply destroy.tfplan

# 2. Delete S3 remote state bucket (all versions), DynamoDB lock table, optional SSH key & verify 0 resources
./cleanup-backend.sh --delete-key --yes
```

Confirm the script finishes with:
`[SUCCESS] Zero active/billable ShopLite resources remain in ap-southeast-1.`

### Final AWS Console Check (Takes 60 Seconds)
1. **IAM → Users → `shoplite-devops` → Security credentials:** Delete or deactivate your `AKIA...` test access key.
2. **AWS Billing Dashboard → Bills** (next day): Confirm no active EIP, NAT Gateway, EBS volume, EC2 instance, or ALB charges are accruing.
