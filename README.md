# terraform-ansible-cicd

Project URL: https://roadmap.sh/projects/nodejs-service-deployment

A small Node.js app deployed to an Azure VM, with infrastructure provisioned by Terraform, configuration and deployment handled by Ansible, and a GitHub Actions pipeline (running on a self-hosted runner) that builds, tests and deploys on every push to `main`.

## Architecture

```
                           GitHub Actions
                    ┌───────────────────────────┐
  git push main ──▶ │ build → test (ubuntu-latest)│
                    │         │                   │
                    │         ▼                   │
                    │  deploy (self-hosted) ───────┼──┐
                    └───────────────────────────┘  │
                                                    │ SSH (private IP)
                                                    ▼
┌───────────────────────── Azure VNet 10.20.0.0/16 ─────────────────────────┐
│                                                                           │
│  subnet-runner (10.20.2.0/24)              subnet-web (10.20.1.0/24)     │
│  ┌──────────────────────┐                  ┌───────────────────────┐    │
│  │ runner-vm             │   private SSH    │ nodejs-vm             │    │
│  │ - GitHub Actions      │ ───────────────▶ │ - Nginx :80 (public)  │    │
│  │   self-hosted runner  │                  │   └▶ Node.js :3000    │    │
│  │ - Ansible pre-installed│                 │      (systemd:       │    │
│  │                        │                 │       node-app)      │    │
│  └──────────────────────┘                  └───────────────────────┘    │
│                                                                           │
└───────────────────────────────────────────────────────────────────────────┘
       ▲ SSH (your IP only)                          ▲ HTTP :80 (public), SSH (your IP + runner subnet)
       │                                              │
   your workstation                              end users / browser
```

Key design points:

- **Node.js never faces the internet.** It binds to `127.0.0.1:3000` and is managed by systemd (`node-app.service`). Nginx is the only public entry point (port 80), reverse-proxying to Node.
- **The app runs as a dedicated, unprivileged user** (`nodeapp`), not root.
- **CI/CD runs on a self-hosted runner, not GitHub's hosted runners**, so the deploy step can reach the app VM over its *private* IP inside the VNet instead of needing public SSH exposed to GitHub's IP ranges. The runner lives in its own subnet, isolated from the app's subnet, and only has the inbound SSH it needs opened on the app VM's NSG.
- **`build` and `test` still run on GitHub-hosted runners** (cheap, ephemeral, no reason to use your own VM for them). Only `deploy` needs the self-hosted runner.

## Repository layout

```
.
├── app/                        # The Node.js application
│   ├── server.js
│   ├── server.test.js
│   └── package.json
│
├── terraform/                  # Azure infrastructure (IaC)
│   ├── main.tf                 # Resource group, VNet, subnets, NSGs, public IPs, both VMs
│   ├── variables.tf
│   ├── outputs.tf
│   ├── providers.tf / backend.tf
│   └── terraform.tfvars        # Not committed — see below
│
├── ansible/                    # Configuration management & deployment
│   ├── ansible.cfg
│   ├── inventory.ini           # Not committed — generated locally / by CI
│   ├── node_service.yml        # Main playbook (runs common + app roles)
│   └── roles/
│       ├── common/             # Base OS setup: Node.js, npm, Nginx, nodeapp user, directories
│       └── app/                # Clones the app, npm ci, systemd service, Nginx vhost
│
└── .github/workflows/deploy.yml  # CI/CD pipeline: build → test → deploy
```

## Infrastructure (Terraform)

Provisions, in a single resource group (`rg-nodejs-lab`):

- One VNet (`10.20.0.0/16`) with two subnets:
  - `subnet-web` (`10.20.1.0/24`) — the app VM (`nodejs-vm`)
  - `subnet-runner` (`10.20.2.0/24`) — the CI self-hosted runner VM (`runner-vm`)
- Two NSGs:
  - App VM: allows inbound HTTP/HTTPS from anywhere, SSH from your own IP (`admin_source_cidr`) **and** from the runner subnet (so the CI runner can deploy over the private network)
  - Runner VM: allows inbound SSH only from your own IP — no public HTTP, since GitHub Actions connects *outbound* from the runner, nothing connects *inbound* to it
- Two Standard public IPs + NICs, one Linux VM each (Ubuntu 24.04 LTS)

```bash
cd terraform
terraform init
terraform plan
terraform apply
```

`terraform.tfvars` is gitignored — you'll need your own with at least:

```hcl
resource_group_name       = "rg-nodejs-lab"
location                  = "East US"
vm_name                   = "nodejs-vm"
admin_username            = "azureuser"
ssh_public_key_path       = "~/.ssh/azure_node_vm.pub"
admin_source_cidr         = "<your-public-ip>/32"
runner_admin_username     = "saksham"
runner_ssh_public_key_path = "~/.ssh/jmonkey_vm1.pub"
```

**Note on `admin_source_cidr`:** this locks SSH down to one IP, which is great for security but breaks the moment your ISP hands you a new dynamic IP. If SSH to either VM suddenly times out (not "connection refused" — actually times out), check your current public IP (`curl https://api.ipify.org`) against this variable first. Update it and re-apply to restore access to both VMs in one step.

## Configuration & deployment (Ansible)

Two roles, run in order by `node_service.yml`:

- **`common`** — updates apt, installs Node.js (via NodeSource) + Nginx, creates the `nodeapp` system user/group and `/opt/node-app` directories.
- **`app`** — clones this repo onto the VM, runs `npm ci --omit=dev`, renders a systemd unit and an Nginx reverse-proxy vhost from templates, and (re)starts both services. Only restarts the app if the Git clone actually changed (new commit).

Manual run (e.g. from your workstation, using the app VM's public IP):

```bash
cd ansible
ansible webservers -m ping
ansible-playbook node_service.yml --tags common   # OS/runtime setup only
ansible-playbook node_service.yml --tags app       # app deploy only
ansible-playbook node_service.yml                  # both
```

`inventory.ini` is gitignored since it bakes in a real IP and SSH key path. A minimal one:

```ini
[webservers]
azure-vm ansible_host=<APP_VM_PUBLIC_IP>

[webservers:vars]
ansible_user=saksham
ansible_ssh_private_key_file=~/.ssh/jmonkey_vm1.pem
ansible_python_interpreter=/usr/bin/python3
```

## CI/CD (GitHub Actions)

`.github/workflows/deploy.yml` triggers on push to `main` (or manually via `workflow_dispatch`) and runs three jobs:

1. **build** (`ubuntu-latest`) — `npm ci` in `app/`, uploads the result as an artifact.
2. **test** (`ubuntu-latest`, needs `build`) — downloads the artifact, runs `npm test` (Node's built-in test runner against `server.test.js`). Deploy cannot proceed if this fails.
3. **deploy** (`runs-on: self-hosted`, needs `test`) — runs on `runner-vm`. Generates an inventory pointing at the app VM's **private** IP, then runs `ansible-playbook node_service.yml --tags app`.

Because the runner is persistent (not a fresh GitHub-hosted VM every time), Ansible, Python and the deploy SSH key are already installed on it — the workflow doesn't install anything, it just uses what's there.

### Required repository secret

| Secret | Value | Why |
|---|---|---|
| `VM_HOST` | App VM's **private** IP (`10.20.1.4`) | The deploy job's generated inventory targets this. Kept as a secret rather than hardcoded so the public repo's history doesn't expose internal network topology, and so it can change without a code edit. |

### Self-hosted runner setup (one-time, on `runner-vm`)

```bash
# On the runner VM:
sudo apt-get update && sudo apt-get install -y ansible git python3 python3-pip

mkdir actions-runner && cd actions-runner
curl -o actions-runner-linux-x64-<version>.tar.gz -L <download-url-from-GitHub-Settings-Actions-Runners>
tar xzf ./actions-runner-linux-x64-<version>.tar.gz

./config.sh --unattended --url https://github.com/<owner>/<repo> --token <one-time-token> --name runner-vm
sudo ./svc.sh install
sudo ./svc.sh start
```

The token comes from **GitHub repo → Settings → Actions → Runners → New self-hosted runner** and is single-use/short-lived — it only authenticates the initial registration. After that, the runner holds its own long-lived credentials and polls GitHub over an outbound connection, so no inbound firewall rule from GitHub is ever needed.

Check runner health without SSH, via **repo → Settings → Actions → Runners** (should show `Idle`/`Active`, not `Offline`), or **repo → Actions** tab for run history — both work even when you can't currently SSH into the VM.

## Local development

```bash
cd app
npm install
npm start          # runs on 127.0.0.1:3000
npm test           # runs server.test.js via node --test
```

## Security notes

- Node.js is never exposed directly to the internet — only via Nginx.
- The app runs under a dedicated, non-login system user (`nodeapp`).
- SSH to both VMs is restricted by NSG to a single source IP (yours) plus, for the app VM, the runner's subnet.
- The self-hosted runner only triggers on `push`/`workflow_dispatch`, never `pull_request` — this matters because a self-hosted runner wired to `pull_request` on a public repo lets anyone who opens a PR run code on your infrastructure.
- Never commit `terraform.tfvars`, `ansible/inventory.ini`, `*.tfstate`, or SSH private keys — all are gitignored.
