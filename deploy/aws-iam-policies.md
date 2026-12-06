# AWS OIDC + ECR + SSM Step-by-Step Console Setup Guide

Pre-filled for your AWS account and Mumbai EC2 instance:
- **AWS Account ID:** `205950089852`
- **Region:** `ap-south-1` (Asia Pacific — Mumbai)
- **EC2 Instance ID:** `i-06d5e4dd491359e94` (`3.109.70.163`)
- **GitHub Repository:** `codemasti-portal/my-codemasti-server`

---

## Step 1 — Create Private ECR Repository (Mumbai, ~\$0.01/mo)

1. Open **AWS Console** → make sure top-right region is **Asia Pacific (Mumbai) `ap-south-1`** → search **Elastic Container Registry (ECR)**.
2. In the left sidebar, click **Private registry → Repositories** → click **Create repository**.
3. **Repository name:** `codemasti/codemasti-api-dev` (keep Visibility = **Private**, leave defaults) → click **Create**.
4. Click into `codemasti/codemasti-api-dev` → left/inner tab **Lifecycle Policy** → click **Create rule**:
   - **Rule priority:** `1`
   - **Rule description:** `Keep only last 2 images`
   - **Image status:** `Any`
   - **Match criteria:** `Count more than` → `2`
   - **Action:** `Expire`
   - Click **Save**.

---

## Step 2 — Create & Attach EC2 Instance Role (`codemasti-ec2-role`)

1. Open **AWS Console** → search **IAM**.
2. Left sidebar → **Access management → Roles** → click **Create role**.
3. **Step 1 (Select trusted entity):**
   - Trusted entity type: **AWS service**
   - Service or use case: **EC2** → select **EC2** radio button → click **Next**.
4. **Step 2 (Add permissions):** Search and check BOTH AWS managed policies:
   - `AmazonSSMManagedInstanceCore`
   - `AmazonEC2ContainerRegistryReadOnly`
   - Click **Next**.
5. **Step 3 (Name, review, and create):**
   - Role name: `codemasti-ec2-role`
   - Click **Create role**.
6. **Attach to your existing EC2 (zero downtime, no reboot):**
   - Go to **EC2 Console (`ap-south-1`) → Instances** → select `i-06d5e4dd491359e94` (`3.109.70.163`).
   - Top-right menu **Actions → Security → Modify IAM role**.
   - Select **`codemasti-ec2-role`** → click **Update IAM role**.
   - *(Wait ~60 seconds; `amazon-ssm-agent` is already running and will auto-register in Systems Manager → Fleet Manager.)*

---

## Step 3 — Add GitHub OIDC Identity Provider (skip if already created)

1. Open **IAM Console** → left sidebar **Access management → Identity providers**.
2. Check if `token.actions.githubusercontent.com` is already listed. If not, click **Add provider**:
   - **Provider type:** `OpenID Connect`
   - **Provider URL:** `https://token.actions.githubusercontent.com`
   - **Audience:** `sts.amazonaws.com`
   - Click **Add provider**.

---

## Step 4 — Create GitHub Actions OIDC Role (`github-actions-codemasti-dev-deploy`)

1. Open **IAM Console → Roles** → click **Create role**.
2. **Step 1 (Select trusted entity):**
   - Choose **Custom trust policy** (simplest & exact!) and paste this JSON:
   ```json
   {
     "Version": "2012-10-17",
     "Statement": [
       {
         "Effect": "Allow",
         "Principal": {
           "Federated": "arn:aws:iam::205950089852:oidc-provider/token.actions.githubusercontent.com"
         },
         "Action": "sts:AssumeRoleWithWebIdentity",
         "Condition": {
           "StringEquals": {
             "token.actions.githubusercontent.com:aud": "sts.amazonaws.com"
           },
           "StringLike": {
             "token.actions.githubusercontent.com:sub": "repo:codemasti-portal/my-codemasti-server:*"
           }
         }
       }
     ]
   }
   ```
   - Click **Next**.
3. **Step 2 (Add permissions):** Leave blank for now → click **Next** (we'll attach the least-privilege inline policy right after creation).
4. **Step 3 (Name, review, and create):**
   - Role name: `github-actions-codemasti-dev-deploy`
   - Click **Create role**.
5. **Attach the Inline Permissions Policy:**
   - In **IAM → Roles**, click on **`github-actions-codemasti-dev-deploy`**.
   - Under the **Permissions** tab → click **Add permissions** (blue dropdown button on the right) → click **Create inline policy**.
   - Switch from `Visual` to the **`JSON`** tab (top right of the policy editor), replace everything with:
   ```json
   {
     "Version": "2012-10-17",
     "Statement": [
       {
         "Sid": "ECRAuth",
         "Effect": "Allow",
         "Action": [
           "ecr:GetAuthorizationToken"
         ],
         "Resource": "*"
       },
       {
         "Sid": "ECRPushDevRepoOnly",
         "Effect": "Allow",
         "Action": [
           "ecr:BatchCheckLayerAvailability",
           "ecr:InitiateLayerUpload",
           "ecr:UploadLayerPart",
           "ecr:CompleteLayerUpload",
           "ecr:PutImage",
           "ecr:BatchGetImage"
         ],
         "Resource": "arn:aws:ecr:ap-south-1:205950089852:repository/codemasti/codemasti-api-dev"
       },
       {
         "Sid": "SSMSendToCodeMastiEC2Only",
         "Effect": "Allow",
         "Action": [
           "ssm:SendCommand"
         ],
         "Resource": [
           "arn:aws:ec2:ap-south-1:205950089852:instance/i-06d5e4dd491359e94",
           "arn:aws:ssm:ap-south-1::document/AWS-RunShellScript"
         ]
       },
       {
         "Sid": "SSMReadCommandOutput",
         "Effect": "Allow",
         "Action": [
           "ssm:GetCommandInvocation"
         ],
         "Resource": "*"
       }
     ]
   }
   ```
   - Click **Next** → Policy name: `codemasti-dev-ecr-ssm-deploy` → click **Create policy**.
   - Copy the **Role ARN** shown at the top of the role page:
     `arn:aws:iam::205950089852:role/github-actions-codemasti-dev-deploy`

---

## Step 5 — Set GitHub Repository Variables on `my-codemasti-server`

Go to `https://github.com/codemasti-portal/my-codemasti-server/settings/variables/actions` → **Variables** tab → **New repository variable** (no secrets needed!):
- `AWS_ROLE_ARN` = `arn:aws:iam::205950089852:role/github-actions-codemasti-dev-deploy`
- `AWS_REGION` = `ap-south-1`
- `ECR_REPOSITORY` = `codemasti/codemasti-api-dev`
- `EC2_INSTANCE_ID` = `i-06d5e4dd491359e94`

*(Important GitHub Actions note: GitHub only lists `workflow_dispatch` workflows in the Actions tab once the workflow files exist on the repository's default branch `main`. Once merged to `main` — or synced — you can trigger **Dev Server Up** from the Actions tab and pick branch `dev`!)*

---

## Step 6 — DNS + Free Certbot SSL + Amplify Env Vars (when ready)

1. In your DNS provider, add an **`A` record**:
   - **Host/Name:** `dev.server` (`dev.server.codemasti.com`)
   - **Value:** `3.109.70.163`
   - *(If Cloudflare, set **DNS Only / grey cloud**.)*
2. Once DNS propagates, run Certbot once on EC2 (Nginx config `/etc/nginx/conf.d/codemasti-dev.conf` is already installed):
   ```bash
   ssh -i ~/Downloads/server-ssh.pem ec2-user@3.109.70.163 \
     "sudo certbot --nginx -d dev.server.codemasti.com --redirect"
   ```
3. Set branch-specific env vars in AWS Amplify (`dev` branch only):
   - `my-codemasti-com` (`dev` branch): `NEXT_PUBLIC_API_BASE_URL=https://dev.server.codemasti.com/v1`
   - `my-codemasti-admin` (`dev` branch): `VITE_API_URL=https://dev.server.codemasti.com/v1` (you do **not** need `VITE_API_PROXY_TARGET` on Amplify — that is only for local `npm run dev`).
