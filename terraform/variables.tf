variable "resource_group_name" {
  description = "Azure Resource Group name"
  type        = string
}

variable "location" {
  description = "Azure region"
  type        = string
}

variable "vm_name" {
  description = "Virtual Machine name"
  type        = string
}

variable "admin_username" {
  description = "Linux VM administrator username"
  type        = string
}

variable "ssh_public_key_path" {
  description = "Path to SSH public key"
  type        = string
}

variable "admin_source_cidr" {
  description = "Public IP allowed to SSH into the VM"
  type        = string
}

variable "vm_size" {
  description = "Azure VM size"
  type        = string
  default     = "Standard_B2s"
}

# ----------------------------------
# Self-hosted CI runner VM
# ----------------------------------

variable "runner_subnet_cidr" {
  description = "Address prefix for the self-hosted runner subnet"
  type        = string
  default     = "10.20.2.0/24"
}

variable "runner_vm_name" {
  description = "Self-hosted runner VM name"
  type        = string
  default     = "runner-vm"
}

variable "runner_admin_username" {
  description = "Self-hosted runner VM administrator username"
  type        = string
  default     = "saksham"
}

variable "runner_ssh_public_key_path" {
  description = "Path to SSH public key for the runner VM"
  type        = string
  default     = "~/.ssh/jmonkey_vm1.pub"
}

variable "runner_vm_size" {
  description = "Azure VM size for the self-hosted runner"
  type        = string
  default     = "Standard_B2ats_v2"
}