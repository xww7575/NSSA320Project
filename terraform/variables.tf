variable "user_id" {
  description = "A user being onboarded"
  type        = string
}

variable "vm_size" {
  description = "Azure VM size"
  type        = string
  default     = "Standard_B2s_v2"
}

variable "admin_password" {
  type      = string
  sensitive = true
}

variable "win_vm_size" {
  type    = string
  default = "Standard_B4s_v2"
}

variable "inventory_path" {
  type    = string
  default = "/home/student/ITOnboardingRepo/NSSA320Project/ansible/inventory.ini"
}

variable "admin_source_ip" {
  description = "Public IPs allowed to manage the VMs"
  type        = string
}
