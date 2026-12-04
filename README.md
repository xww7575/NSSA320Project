# NSSA320Project - Cross-Platform IT Onboarding
# NSSA320Project – Cross-Platform IT Onboarding

Automated onboarding of a new employee or developer across **Linux and Windows**.
**Terraform** provisions the Azure hosts, and **Ansible** (run through **AWX**) creates the
user accounts, installs development tools, builds per-user directories, and sets environment
variables over **SSH** and **WinRM**.

Adding another user only requires adding an entry to a variables file. No tasks are duplicated.

---

## Architecture

```mermaid
flowchart LR
  subgraph LAB["RIT Lab Network (RLES)"]
    CN["Control node – RHEL 9<br/>Terraform + AWX (K3s)"]
  end
  GH[("GitHub repo")]
  subgraph AZ["Azure – Sweden Central / rg-onboard-&lt;user_id&gt;"]
    ARM["Azure Resource Manager"]
    subgraph VNET["VNet 10.0.0.0/16 · Subnet 10.0.1.0/24 + NSG"]
      LX["Linux VM – Ubuntu 22.04<br/>linuxusr.swedencentral.cloudapp.azure.com"]
      WN["Windows 11 VM<br/>winusr.swedencentral.cloudapp.azure.com"]
    end
  end
  USER(["New employee"])
  CN -- "Terraform · HTTPS 443" --> ARM
  GH -- "Project sync" --> CN
  CN -- "Ansible · SSH 22" --> LX
  CN -- "Ansible · WinRM HTTPS 5986" --> WN
  USER -. "SSH key" .-> LX
  USER -. "RDP 3389" .-> WN
```

| Component | Role |
|---|---|
| **Control node** (RHEL 9, RLES) | Runs Terraform and hosts AWX on single-node K3s (AWX Operator 2.19.1 / AWX 24.6.1) |
| **Linux VM** (`vm-user`) | Ubuntu 22.04 LTS onboarding target, managed over SSH |
| **Windows VM** (`win11-user`) | Windows 11 Pro 24H2 onboarding target, managed over WinRM HTTPS |
| **GitHub** | Source of truth for playbooks, variables and inventory; AWX syncs from it |

### Azure resources

| VM | OS / image | Size | vCPU | RAM | Key services |
|---|---|---|---|---|---|
| Linux (`vm-<user_id>`) | Canonical Ubuntu 22.04 LTS | `Standard_B2s_v2` | 2 | 8 GiB | sshd (22) |
| Windows (`win11-<user_id>`) | Windows 11 Pro 24H2 (`MicrosoftWindowsDesktop`) | `Standard_B4s_v2` | 4 | 16 GiB | WinRM HTTPS (5986), RDP (3389) |

Both VMs share one VNet (`10.0.0.0/16`), one subnet (`10.0.1.0/24`) and one NSG. Each has a
static Standard public IP with an **Azure DNS label**, so the hostnames stay the same when the
VMs are rebuilt.

---

## Repository layout

```
NSSA320Project/
├── terraform/
│   ├── providers.tf            # azurerm provider (~> 4.0)
│   ├── variables.tf            # user_id, VM sizes, admin_password (sensitive)
│   └── main.tf                 # RG, VNet, NSG, public IPs + DNS labels, VMs, WinRM extension, outputs
├── ansible/
│   ├── group_project.yaml      # Playbook: "Linux Set Up" + "Windows Set Up" plays
│   ├── inventory.ini           # Hosts by DNS name, grouped into [linux] and [windows]
│   └── group_vars/
│       └── all/
│           └── main.yaml       # Users list, packages, directories, environment variable names
├── collections/
│   └── requirements.yaml       # Collections AWX installs on project sync
└── .gitignore                  # Keeps state, tfvars and keys out of Git
```

---

## Prerequisites

- RHEL 9 control node registered with RIT's Red Hat server, with `git`, Terraform and the Azure CLI installed
- An Azure subscription with quota for **6 vCPUs** in Sweden Central (2 for Linux + 4 for Windows)
- An SSH key pair at `~/.ssh/azure_rsa` / `~/.ssh/azure_rsa.pub` on the control node
- AWX installed on the control node (instructor-provided script)

---

## 1. Provision the VMs (Terraform)

Always run Terraform from **this repo's `terraform/` folder**, so there is one state file.

Create `terraform/terraform.tfvars` (gitignored, never commit it):

```hcl
user_id        = "user"
admin_password = "<strong-windows-admin-password>"
```

Then:

```bash
cd terraform
az login
terraform init
terraform plan
terraform apply
terraform output
```

Outputs include `linux_fqdn`, `windows_fqdn`, an SSH command and a WinRM test command.
A Custom Script Extension enables WinRM over HTTPS (self-signed certificate) on the Windows VM,
so it is ready for Ansible as soon as the apply finishes.

Tear everything down when finished:

```bash
terraform destroy
```

---

## 2. Configure AWX

| AWX object | Setting |
|---|---|
| **Organization** | `NSSA320-Onboarding` |
| **Project** | Git, `https://github.com/xww7575/NSSA320Project.git`, branch `main` |
| **Inventory** | Source: *Sourced from a Project* → `ansible/inventory.ini` (Overwrite, Overwrite variables, Update on launch) |
| **Credential – Linux** | Machine · user `azureuser` · SSH private key `~/.ssh/azure_rsa` · privilege escalation `sudo` |
| **Credential – Windows** | Machine · Windows admin user and password · no privilege escalation |
| **Job template – Linux** | Playbook `ansible/group_project.yaml` · Linux credential · Limit `linux` · Privilege Escalation ✅ |
| **Job template – Windows** | Playbook `ansible/group_project.yaml` · Windows credential · Limit `windows` · Privilege Escalation ❌ |
| **Workflow (optional)** | Linux template → (on success) → Windows template |

After any change to the repo: **sync the Project, then sync the inventory source**.

---

## 3. What the playbook does

For every user in `ansible/group_vars/all/main.yaml`:

| Step | Linux | Windows |
|---|---|---|
| Install dev tools | `ansible.builtin.package` → `lin_packages` | `chocolatey.chocolatey.win_chocolatey` → `win_packages` |
| Create the account | `ansible.builtin.user` (with home directory) | `ansible.windows.win_user` |
| SSH access | `ansible.posix.authorized_key` | n/a |
| Per-user directory | `{{ lin_dir }}/<user>`, owned by the user, mode `lin_dir_perms` | `{{ win_dir }}\<user>` |
| Environment variable | `export ENVIRONMENT_VARIABLE_LINUX=<user>` in `~/.bashrc` | machine-level `ENVIRONMENT_VARIABLE_WINDOWS_<USER>` |

---

## 4. Add a new user

Only the variables file changes:

```yaml
# ansible/group_vars/all/main.yaml
users:
  - name: xwise
    ssh_key: "ssh-ed25519 AAAA... "
    win_password: "..."

  - name: newhire            # ← add an entry
    ssh_key: "ssh-ed25519 AAAA... "
    win_password: "..."
```

```bash
git add ansible/group_vars/all/main.yaml
git commit -m "Onboard newhire"
git push
```

Then in AWX: sync the Project and run the Linux and Windows templates (or the workflow).

---

## 5. Verify and prove idempotency

1. **First run:** `failed=0` and `unreachable=0`, with `changed` > 0 for new users.
2. **Run again with no changes:** the PLAY RECAP shows **`changed=0`** on both hosts.
3. **After adding a user:** only that user's tasks report `changed`, and the next run is back to `changed=0`.

Spot checks on the hosts:

```bash
# Linux
id <user>
ls -ld /main/home/<user>
git --version
```

```powershell
# Windows
Get-LocalUser <user>
Test-Path C:\HomeStart\<user>
[Environment]::GetEnvironmentVariable("ENVIRONMENT_VARIABLE_WINDOWS_<USER>", "Machine")
```

---

## Troubleshooting

| Symptom | Cause | Fix |
|---|---|---|
| Inventory sync: *Unable to parse inventory.ini* | File committed as executable, so Ansible ran it as a script | `chmod -x` + `git update-index --chmod=-x ansible/inventory.ini` |
| Inventory sync: *source not existing* | AWX's copy of the repo is out of date | Sync the Project, then the inventory source |
| `couldn't resolve module ... win_chocolatey` | Collection missing from the AWX execution environment | Keep it listed in `collections/requirements.yaml` and re-sync the Project |
| `'lin_packages' is undefined` | Both `group_vars/all.yaml` and `group_vars/all/` existed; the folder wins | Keep all shared variables inside `group_vars/all/` |
| *powershell shell family is incompatible with the sudo become plugin* | Linux template ran the Windows play with sudo | Set Limit `linux` / `windows` on each template |
| Host unreachable after a rebuild | Inventory pointed at old IPs | Inventory uses the Azure DNS names, which follow the new IPs |
| Terraform wants to create everything / *resource group already exists* | Terraform run from a folder with a different state file | Run Terraform only from this repo's `terraform/` folder |

---

## Security notes

- **Secrets stay out of Git.** `terraform.tfvars`, `*.tfstate`, private keys and vault files are gitignored. SSH keys and Windows passwords used by Ansible are stored as encrypted **AWX credentials**, not in the inventory.
- **Known follow-ups:**
  - Remove `ansible_user` / `ansible_password` from `ansible/inventory.ini`; the AWX Windows credential supplies them. Any password previously committed should be treated as exposed and changed.
  - Move per-user `win_password` values out of `main.yaml` (AWX survey or extra variables, or Ansible Vault), and add `loop_control: { label: "{{ item.name }}" }` or `no_log: true` so passwords don't appear in job output.
  - The NSG currently allows 22, 3389 and 5986 from any source (`*`). Restrict `source_address_prefix` to the lab network's public IP.

---

## Course

NSSA320 – Configuration Management, Rochester Institute of Technology.
