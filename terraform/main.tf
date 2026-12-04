# ---------- RESOURCE GROUP ----------
resource "azurerm_resource_group" "rg" {
  name     = "rg-onboard-${var.user_id}"
  location = "swedencentral"
}

# ---------- VIRTUAL NETWORK ----------
resource "azurerm_virtual_network" "vnet" {
  name                = "vnet-${var.user_id}"
  address_space       = ["10.0.0.0/16"]
  location            = azurerm_resource_group.rg.location
  resource_group_name = azurerm_resource_group.rg.name
}

resource "azurerm_subnet" "subnet" {
  name                 = "subnet1"
  resource_group_name  = azurerm_resource_group.rg.name
  virtual_network_name = azurerm_virtual_network.vnet.name
  address_prefixes     = ["10.0.1.0/24"]
}

# ---------- NETWORK SECURITY GROUP ----------
resource "azurerm_network_security_group" "nsg" {
  name                = "nsg-ssh"
  location            = azurerm_resource_group.rg.location
  resource_group_name = azurerm_resource_group.rg.name

  security_rule {
    name                       = "Allow_SSH"
    priority                   = 1001
    direction                  = "Inbound"
    access                     = "Allow"
    protocol                   = "Tcp"
    source_port_range          = "*"
    destination_port_range     = "22"
    source_address_prefix      = var.admin_source_ip
    destination_address_prefix = "*"
  }

  security_rule {
    name                       = "Allow_RDP"
    priority                   = 1002
    direction                  = "Inbound"
    access                     = "Allow"
    protocol                   = "Tcp"
    source_port_range          = "*"
    destination_port_range     = "3389"
    source_address_prefix      = var.admin_source_ip
    destination_address_prefix = "*"
  }

  security_rule {
    name                       = "Allow_WinRM_HTTPS"
    priority                   = 1003
    direction                  = "Inbound"
    access                     = "Allow"
    protocol                   = "Tcp"
    source_port_range          = "*"
    destination_port_range     = "5986"
    source_address_prefix      = var.admin_source_ip
    destination_address_prefix = "*"
  }
}

# ---------- PUBLIC IP ----------
resource "azurerm_public_ip" "pip" {
  name                = "pip-${var.user_id}"
  location            = azurerm_resource_group.rg.location
  resource_group_name = azurerm_resource_group.rg.name
  allocation_method   = "Static"
  sku                 = "Standard"
  domain_name_label   = "linuxusr"
}

# Windows VM
resource "azurerm_public_ip" "pip_win" {
  name                = "pip-win-${var.user_id}"
  location            = azurerm_resource_group.rg.location
  resource_group_name = azurerm_resource_group.rg.name
  allocation_method   = "Static"
  sku                 = "Standard"
  domain_name_label   = "winusr"
}


# ---------- Associate NSG with Subnet  ----------
resource "azurerm_subnet_network_security_group_association" "nsg_assoc" {
  subnet_id                 = azurerm_subnet.subnet.id
  network_security_group_id = azurerm_network_security_group.nsg.id
}

# ---------- NETWORK INTERFACE ----------
resource "azurerm_network_interface" "nic" {
  name                = "nic-${var.user_id}"
  location            = azurerm_resource_group.rg.location
  resource_group_name = azurerm_resource_group.rg.name

  ip_configuration {
    name                          = "ipconfig"
    subnet_id                     = azurerm_subnet.subnet.id
    private_ip_address_allocation = "Dynamic"
    public_ip_address_id          = azurerm_public_ip.pip.id
  }
}

# NIC for Win VM
resource "azurerm_network_interface" "nic_win" {
  name                = "nic-win-${var.user_id}"
  location            = azurerm_resource_group.rg.location
  resource_group_name = azurerm_resource_group.rg.name

  ip_configuration {
    name                          = "ipconfig-win"
    subnet_id                     = azurerm_subnet.subnet.id
    private_ip_address_allocation = "Dynamic"
    public_ip_address_id          = azurerm_public_ip.pip_win.id
  }
}


# ---------- LINUX VIRTUAL MACHINE ----------
resource "azurerm_linux_virtual_machine" "vm" {
  name                = "vm-${var.user_id}"
  resource_group_name = azurerm_resource_group.rg.name
  location            = azurerm_resource_group.rg.location
  size                = var.vm_size
  admin_username      = "azureuser"
  network_interface_ids = [
    azurerm_network_interface.nic.id
  ]

  admin_ssh_key {
    username   = "azureuser"
    public_key = file("~/.ssh/azure_rsa.pub")
  }

  os_disk {
    caching              = "ReadWrite"
    storage_account_type = "Standard_LRS"
  }

  source_image_reference {
    publisher = "Canonical"
    offer     = "0001-com-ubuntu-server-jammy"
    sku       = "22_04-lts"
    version   = "latest"
  }
}

#------------ WINDOWS 11 VIRTUAL MACHINE ---------
resource "azurerm_windows_virtual_machine" "win11" {
  name                = "win11-${var.user_id}"
  computer_name       = substr("win-${var.user_id}", 0, 15)
  resource_group_name = azurerm_resource_group.rg.name
  location            = azurerm_resource_group.rg.location
  size                = var.win_vm_size
  admin_username      = "azureuser"
  admin_password      = var.admin_password
  license_type        = "Windows_Client"
  network_interface_ids = [
    azurerm_network_interface.nic_win.id
  ]

  secure_boot_enabled = true
  vtpm_enabled        = true

  os_disk {
    caching              = "ReadWrite"
    storage_account_type = "StandardSSD_LRS"
  }

  source_image_reference {
    publisher = "MicrosoftWindowsDesktop"
    offer     = "windows-11"
    sku       = "win11-24h2-pro"
    version   = "latest"
  }
}
# ----------- WINRM SETUP ---------------
resource "azurerm_virtual_machine_extension" "winrm" {
  name                 = "enable-winrm"
  virtual_machine_id   = azurerm_windows_virtual_machine.win11.id
  publisher            = "Microsoft.Compute"
  type                 = "CustomScriptExtension"
  type_handler_version = "1.10"

  settings = jsonencode({
    commandToExecute = "powershell -ExecutionPolicy Unrestricted -Command \"Enable-PSRemoting -Force -SkipNetworkProfileCheck; $cert = New-SelfSignedCertificate -DnsName $env:COMPUTERNAME -CertStoreLocation Cert:\\LocalMachine\\My; Get-ChildItem WSMan:\\LocalHost\\Listener | Where-Object { $_.Keys -contains 'Transport=HTTPS' } | Remove-Item -Recurse -Force; New-Item -Path WSMan:\\LocalHost\\Listener -Transport HTTPS -Address * -CertificateThumbPrint $cert.Thumbprint -Force; New-NetFirewallRule -DisplayName 'WinRM HTTPS' -Direction Inbound -LocalPort 5986 -Protocol TCP -Action Allow\""
  })
}

# ---------- ANSIBLE INVENTORY --------
resource "local_file" "ansible_inventory" {
  filename        = var.inventory_path
  file_permission = "0600"

  content = templatefile("${path.module}/inventory.tpl", {
    linux_name       = "vm-${var.user_id}"
    linux_fqdn       = azurerm_public_ip.pip.fqdn
    windows_name     = "win11-${var.user_id}"
    windows_fqdn     = azurerm_public_ip.pip_win.fqdn
    windows_user     = "azureuser"
    windows_password = var.admin_password
  })

  depends_on = [
    azurerm_linux_virtual_machine.vm,
    azurerm_virtual_machine_extension.winrm
  ]
}

# ---------- OUTPUTS ----------
output "ssh_command" {
  value = "ssh -i ~/.ssh/azure_rsa azureuser@${azurerm_public_ip.pip.ip_address}"
}

output "windows_rdp_address" {
  value = "${azurerm_public_ip.pip_win.ip_address}:3389"
}

output "windows_winrm_test" {
  value = "Enter-PSSession -ComputerName ${azurerm_public_ip.pip_win.ip_address} -Port 5986 -UseSSL -Credential azureuser -SessionOption (New-PSSessionOption -SkipCACheck -SkipCNCheck)"
}

output "linux_fqdn" {
  value = azurerm_public_ip.pip.fqdn
}

output "windows_fqdn" {
  value = azurerm_public_ip.pip_win.fqdn
}
