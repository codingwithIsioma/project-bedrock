# Project Bedrock

Google's Online Boutique (v0.10.7) running on Amazon EKS in `us-east-1`. The infrastructure is built with Terraform, the shop is deployed with Helm behind an Application Load Balancer, and GitHub Actions automates both, using OIDC instead of stored AWS keys.

## Architecture

![Project Bedrock architecture](architecture.png)

A request reaches the store like this:

```
Internet → ALB (internet-facing, port 80) → frontend pods → other microservices (gRPC, inside the cluster)
                                                            ↓
                                                  cartservice → ElastiCache Redis
```

**Network (`terraform/vpc.tf`)**

- VPC `project-bedrock-vpc` (`10.0.0.0/16`) across two Availability Zones (`us-east-1a`, `us-east-1b`).
- Two public subnets (`10.0.1.0/24`, `10.0.2.0/24`) hold the ALB and the NAT gateway. They are tagged `kubernetes.io/role/elb`.
- Two private subnets (`10.0.3.0/24`, `10.0.4.0/24`) hold the EKS nodes and Redis. They are tagged `kubernetes.io/role/internal-elb`.
- An internet gateway serves the public subnets. A single NAT gateway gives the private subnets outbound access.

**Compute (`terraform/eks.tf`)**

- EKS cluster `project-bedrock-cluster` (Kubernetes 1.37). The API, audit and authenticator logs are enabled, and access is managed with access entries (`authentication_mode = API`).
- Managed node group `bedrock-nodes` runs 3 × `t3.medium` nodes (AL2023) in the private subnets.
- The add-ons are vpc-cni, coredns, kube-proxy and eks-pod-identity-agent.
- The AWS Load Balancer Controller runs in `kube-system`. It uses Pod Identity with the IAM role `bedrock-lbc`, and it creates the ALB from `k8s/ingress.yaml`.

**Data (`terraform/elasticache.tf`, `terraform/secrets.tf`)**

- Cluster `bedrock-cart-redis` runs Redis on a single `cache.t4g.micro` node in the private subnets.
- Its security group, `bedrock-cache-sg`, only allows TCP 6379 from inside the VPC.
- The connection string (`<host>:6379`) is stored in Secrets Manager as `project-bedrock/cart-redis`. It is read when the shop is deployed and is never committed.

**Images (`terraform/ecr.tf`)**

- There are 11 ECR repositories, one per service, named `project-bedrock/<service>`.
- Every repository scans images on push and keeps only the last 10 images.

**Access (`terraform/iam.tf`, `terraform/eks.tf`)**

- IAM user `bedrock-dev-view` has `ReadOnlyAccess` in AWS and `AmazonEKSViewPolicy` in the cluster. Developers can look but not change anything.
- IAM role `bedrock-github-actions` is assumed by GitHub Actions through the GitHub OIDC provider. It is limited to this repository and has cluster-admin access to EKS.

**Monitoring (`monitoring/kps-values.yaml`)**

- kube-prometheus-stack (release `kps`, namespace `monitoring`) runs Prometheus, Grafana, node-exporter and kube-state-metrics.
- Grafana is only reached through `kubectl port-forward`. It is not exposed to the internet.

**Cost guard (`terraform/budget.tf`)**

- Budget `bedrock-budget` is a $20 monthly limit on resources tagged `Project=barakat-2026-capstone`. It sends an email alert at 80% of actual spend.

**State (`terraform/backend.tf`)**

- Terraform state is stored in the S3 bucket `bedrock-tfstate-bar260246`, with encryption and S3 native state locking.

## Prerequisites

**Tools**

- Terraform 1.10 or newer, which is needed for `use_lockfile` in the S3 backend
- AWS CLI v2
- kubectl
- Helm 3.8 or newer, which is needed for OCI charts
- Docker with Buildx
- The AWS Emulator image, for the rehearsal

**AWS**

- An AWS account and an IAM identity with administrator access, configured as an AWS CLI profile.
- The S3 state bucket `bedrock-tfstate-bar260246` in `us-east-1`, created once beforehand:
  ```bash
  aws s3api create-bucket --bucket bedrock-tfstate-bar260246 --region us-east-1
  aws s3api put-bucket-versioning --bucket bedrock-tfstate-bar260246 \
    --versioning-configuration Status=Enabled
  ```
- A `terraform/terraform.tfvars` file. It is gitignored. It needs at least the email address that receives budget alerts:
  ```hcl
  budget_email = "you@example.com"
  ```

**GitHub**

Configure these in the repository settings:

| Setting     | Name                     | Value                                                       |
| ----------- | ------------------------ | ----------------------------------------------------------- |
| Secret      | `OIDC_PROVIDER_ROLE_ARN` | The `github_actions_role_arn` Terraform output              |
| Variable    | `BUDGET_EMAIL`           | The budget alert email                                      |
| Environment | `production`             | With a required reviewer, so no apply runs without approval |

No AWS access keys are stored in GitHub.

## Rehearsal on the AWS Emulator

Before anything is created on real AWS, the Terraform code is applied against the AWS Emulator, which runs locally in Docker. Running it twice proves two things: the code creates everything without errors, and a second plan finds no changes.

1. **Start the emulator** on port 9297:

   ```bash
   docker run --rm -d --name aws-emulator --memory=2g -p 127.0.0.1:9297:9297 \
     -e HOME="$HOME" -v "$HOME/.aws/emulator:$HOME/.aws/emulator" \
     aws-emulator -p 9297 --telemetry off
   ```

   The emulator writes its credentials and CA certificate to `~/.aws/emulator/9297/`.

2. **Point the AWS CLI and Terraform at the emulator** in the same terminal:

   ```bash
   export AWS_ENDPOINT_URL=https://127.0.0.1:9297
   export AWS_CA_BUNDLE=~/.aws/emulator/9297/ca.pem
   export AWS_CONFIG_FILE=~/.aws/emulator/9297/config
   export AWS_SHARED_CREDENTIALS_FILE=~/.aws/emulator/9297/emulator_credentials
   export TF_DATA_DIR=.terraform-emulator
   ```

3. **Use a local backend.** Create `terraform/emulator_override.tf` (gitignored) so that the rehearsal never touches the real S3 state:

   ```hcl
   terraform {
     backend "local" {
       path = "emulator.tfstate"
     }
   }
   ```

4. **Apply, then plan again:**

   ```bash
   cd terraform
   terraform init
   terraform apply -auto-approve -var-file=emulator.tfvars -no-color | tee ../evidence/emulator-apply.txt
   terraform plan -var-file=emulator.tfvars -no-color | tee ../evidence/emulator-replan.txt
   ```

   `emulator.tfvars` sets `use_emulator = true`. That switches the provider to the emulator endpoints and skips the budget, which the emulator does not support.

5. **Expected results**, saved in `evidence/`:
   - `emulator-apply.txt` ends with `Apply complete! Resources: 67 added`.
   - `emulator-replan.txt` reports `No changes.`

6. **Clean up before using real AWS:**
   - Stop the emulator with `docker stop aws-emulator`.
   - Delete `emulator.tfstate` before the next rehearsal.
   - Move `emulator_override.tf` out of `terraform/`.
   - Open a new terminal, so that none of the emulator variables are set.

## Deploy

Run these from the repository root against real AWS, in a fresh terminal with a non-root profile.

**1. Provision the infrastructure (about 15–20 minutes)**

```bash
export AWS_PROFILE=<non-root-profile> AWS_REGION=us-east-1
cd terraform
terraform init
terraform plan
terraform apply
terraform output
cd ..
```

**2. Connect kubectl to the cluster**

```bash
aws eks update-kubeconfig --name project-bedrock-cluster --region us-east-1
kubectl get nodes   # 3 nodes, all Ready
```

**3. Build the images and push them to ECR**

The pipeline does this on every push to `main`. To do it by hand:

```bash
REGISTRY=$(terraform -chdir=terraform output -raw ecr_repository_prefix | cut -d/ -f1)
TAG=$(git rev-parse HEAD)
aws ecr get-login-password --region us-east-1 | docker login --username AWS --password-stdin "$REGISTRY"

for svc in adservice checkoutservice currencyservice emailservice frontend loadgenerator \
           paymentservice productcatalogservice recommendationservice shippingservice; do
  docker buildx build --platform linux/amd64 -t "$REGISTRY/project-bedrock/$svc:$TAG" --push "src/$svc"
done
# cartservice's Dockerfile lives one level deeper
docker buildx build --platform linux/amd64 -t "$REGISTRY/project-bedrock/cartservice:$TAG" --push src/cartservice/src
```

**4. Install the AWS Load Balancer Controller**

```bash
helm repo add eks https://aws.github.io/eks-charts
VPC_ID=$(terraform -chdir=terraform output -raw vpc_id)
helm upgrade --install aws-load-balancer-controller eks/aws-load-balancer-controller -n kube-system \
  --version 3.6.3 \
  --set clusterName=project-bedrock-cluster \
  --set region=us-east-1 \
  --set vpcId="$VPC_ID" \
  --set serviceAccount.create=true \
  --set serviceAccount.name=aws-load-balancer-controller \
  --wait --timeout 5m
```

The controller gets its AWS permissions through the Pod Identity association that Terraform created. No IRSA annotation is needed.

**5. Deploy the shop**

This reads the Redis connection string from Secrets Manager:

```bash
REDIS=$(aws secretsmanager get-secret-value --secret-id project-bedrock/cart-redis \
  --query SecretString --output text)
helm upgrade --install onlineboutique ./helm-chart \
  -n online-boutique --create-namespace \
  -f helm/values-eks.yaml \
  --set images.repository="$REGISTRY/project-bedrock" \
  --set images.tag="$TAG" \
  --set cartDatabase.connectionString="$REDIS" \
  --wait --timeout 10m
```

`helm/values-eks.yaml` makes the cart use Redis without creating the in-cluster `redis-cart` pod. It also turns off the frontend's public LoadBalancer Service, because the ALB replaces it, and keeps the load generator on.

**6. Expose the shop through the ALB**

```bash
kubectl apply -f k8s/ingress.yaml
kubectl get ingress boutique-ingress -n online-boutique   # ADDRESS is the store URL (takes 2–3 minutes)
curl -s -o /dev/null -w '%{http_code}\n' "http://<ALB-address>/_healthz"   # 200
```

**7. Install monitoring**

```bash
helm upgrade --install kps oci://ghcr.io/prometheus-community/charts/kube-prometheus-stack \
  -n monitoring --create-namespace \
  -f monitoring/kps-values.yaml \
  --wait --timeout 10m

kubectl get secret kps-grafana -n monitoring -o jsonpath='{.data.admin-password}' | base64 -d; echo
kubectl port-forward -n monitoring svc/kps-grafana 3000:80   # open http://localhost:3000, user "admin"
```

The dashboard **Kubernetes / Compute Resources / Namespace (Pods)**, filtered to the `online-boutique` namespace, shows the shop's pods (`evidence/grafana-boutique.png`).

**8. Check developer access**

Use the `bedrock-dev-view` credentials in a separate AWS CLI profile:

```bash
aws eks update-kubeconfig --name project-bedrock-cluster --region us-east-1 --profile <dev-profile>
kubectl get pods -A                # allowed
kubectl auth can-i delete pods     # no
```

## Pipeline

There are two GitHub Actions workflows in `.github/workflows/`. Both log in to AWS with GitHub OIDC (`id-token: write`) by assuming `bedrock-github-actions`. That role trusts only tokens from this repository, and no long-lived keys are stored.

**`terraform.yml`: infrastructure changes**

This workflow runs when a change touches `terraform/**`.

| Trigger                | Job     | What it does                                                                                                                  |
| ---------------------- | ------- | ----------------------------------------------------------------------------------------------------------------------------- |
| Pull request to `main` | `plan`  | Runs `terraform init`, `fmt -check`, `validate` and `plan`, then posts the plan as a PR comment headed `### Terraform plan`   |
| Push to `main` (merge) | `apply` | Runs in the `production` environment. It pauses until a required reviewer approves, then runs `terraform apply -auto-approve` |

The budget email comes from the repository variable `BUDGET_EMAIL` as `TF_VAR_budget_email`. CI and local runs share the same S3 state, which has locking.

**`deploy.yml`: application changes**

This workflow runs on a push to `main` that touches `src/**`, `helm/**` or `k8s/**`. It can also be started by hand with `workflow_dispatch`.

1. **`build`** builds all 11 services in parallel with a matrix, for `linux/amd64`. It pushes each image to `project-bedrock/<service>` in ECR, tagged with the commit SHA.
2. **`deploy`** runs after every build succeeds:
   - It connects kubectl to `project-bedrock-cluster`.
   - It installs or upgrades the AWS Load Balancer Controller.
   - It reads the Redis connection string from Secrets Manager and runs `helm upgrade --install` with the new image tag.
   - It applies `k8s/ingress.yaml`.
   - It waits for the ALB address and polls `http://<ALB>/_healthz`. The run fails unless the store returns `200`.

## Teardown

The ALB and its security groups are created by the Load Balancer Controller, not by Terraform. **Delete the Ingress first.** If you skip this, the ALB is left behind, and `terraform destroy` cannot delete the VPC and subnets it uses.

1. **Delete the Ingress and wait for the ALB to disappear:**

   ```bash
   kubectl delete -f k8s/ingress.yaml
   aws elbv2 describe-load-balancers --region us-east-1 \
     --query "LoadBalancers[?starts_with(LoadBalancerName, 'k8s-onlinebo')].LoadBalancerName"
   # repeat until it returns []
   ```

2. **Uninstall the Helm releases:**

   ```bash
   helm uninstall kps -n monitoring
   helm uninstall onlineboutique -n online-boutique
   helm uninstall aws-load-balancer-controller -n kube-system
   ```

3. **Destroy the infrastructure:**

   ```bash
   cd terraform
   terraform destroy
   ```

   ECR repositories are created with `force_delete`, so their images are removed too. The Secrets Manager secret is created with `recovery_window_in_days = 0`, so it is deleted immediately and the name can be reused.

   To check that nothing billable is left, run these. They should all come back empty:

   ```bash
   aws eks list-clusters --region us-east-1
   aws elasticache describe-cache-clusters --region us-east-1 --query 'CacheClusters[].CacheClusterId'
   aws ec2 describe-nat-gateways --region us-east-1 --filter Name=state,Values=available --query 'NatGateways[].NatGatewayId'
   aws ec2 describe-addresses --region us-east-1 --query 'Addresses[].PublicIp'
   ```

4. **Delete the access key of `bedrock-dev-view` if Terraform did not, then empty and delete the state bucket.**

   The access key and the console password are created by hand, outside Terraform. AWS refuses to delete a user that still has them, so `terraform destroy` can stop with a `DeleteConflict` error on `bedrock-dev-view`. If that happens, delete them, then run `terraform destroy` again:

   ```bash
   aws iam list-access-keys --user-name bedrock-dev-view --query 'AccessKeyMetadata[].AccessKeyId' --output text
   aws iam delete-access-key --user-name bedrock-dev-view --access-key-id <key-id>
   aws iam delete-login-profile --user-name bedrock-dev-view
   cd terraform && terraform destroy && cd ..
   ```

   The state bucket has versioning turned on, so emptying it means deleting every object version and delete marker, not just the current files:

   ```bash
   BUCKET=bedrock-tfstate-bar260246
   aws s3api delete-objects --bucket "$BUCKET" --delete "$(aws s3api list-object-versions --bucket "$BUCKET" \
     --query '{Objects: [Versions, DeleteMarkers][][].{Key: Key, VersionId: VersionId}}' --output json)"
   aws s3api delete-bucket --bucket "$BUCKET" --region us-east-1
   ```

   You can also use the **Empty** button for the bucket in the S3 console, then **Delete**.
