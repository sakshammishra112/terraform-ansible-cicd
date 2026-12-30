
# ----------------------------------
# 1. Resource Group
# ----------------------------------

resource "azurerm_resource_group" "rg" {
  name     = var.resource_group_name
  location = var.location
}

# ----------------------------------
# 2. Virtual Network
# ----------------------------------

resource "azurerm_virtual_network" "vnet" {
  name                = "vnet-nodejs-lab"
  address_space       = ["10.20.0.0/16"]
  location            = azurerm_resource_group.rg.location
  resource_group_name = azurerm_resource_group.rg.name
}

# ----------------------------------
# 3. Subnet
# ----------------------------------

resource "azurerm_subnet" "subnet" {
  name                 = "subnet-web"
  resource_group_name  = azurerm_resource_group.rg.name
  virtual_network_name = azurerm_virtual_network.vnet.name
  address_prefixes     = ["10.20.1.0/24"]
}

# ----------------------------------
# 4. Network Security Group
# ----------------------------------

resource "azurerm_network_security_group" "nsg" {
  name                = "nsg-nodejs-vm"
  location            = azurerm_resource_group.rg.location
  resource_group_name = azurerm_resource_group.rg.name

  # SSH - Only your public IP
  security_rule {
    name                       = "Allow-SSH"
    priority                   = 1000
    direction                  = "Inbound"
    access                     = "Allow"
    protocol                   = "Tcp"
    source_port_range          = "*"
    destination_port_range     = "22"
    source_address_prefix      = var.admin_source_cidr
    destination_address_prefix = "*"
  }

  # SSH - Allow the self-hosted runner subnet (private network) to deploy via Ansible
  security_rule {
    name                       = "Allow-SSH-From-Runner-Subnet"
    priority                   = 1005
    direction                  = "Inbound"
    access                     = "Allow"
    protocol                   = "Tcp"
    source_port_range          = "*"
    destination_port_range     = "22"
    source_address_prefix      = var.runner_subnet_cidr
    destination_address_prefix = "*"
  }

  # HTTP - Public access
security_rule {
    name                       = "Allow-HTTP"
    priority                   = 1010
    direction                  = "Inbound"
    access                     = "Allow"
    protocol                   = "Tcp"
    source_port_range          = "*"
    destination_port_range     = "80"
    source_address_prefix      = "*"
    destination_address_prefix = "*"
  }
  # HTTPS
  security_rule {
    name                       = "Allow-HTTPS"
    priority                   = 1020
    direction                  = "Inbound"
    access                     = "Allow"
    protocol                   = "Tcp"
    source_port_range          = "*"
    destination_port_range     = "443"
    source_address_prefix      = "*"
    destination_address_prefix = "*"
  }
}

# ----------------------------------
# 5. Associate NSG with Subnet
# ----------------------------------

resource "azurerm_subnet_network_security_group_association" "nsg_association" {
  subnet_id                 = azurerm_subnet.subnet.id
  network_security_group_id = azurerm_network_security_group.nsg.id
}

# ----------------------------------
# 6. Public IP
# ----------------------------------

resource "azurerm_public_ip" "public_ip" {
  name                = "pip-nodejs-vm"
  location            = azurerm_resource_group.rg.location
  resource_group_name = azurerm_resource_group.rg.name

  allocation_method = "Static"
  sku               = "Standard"
}

# ----------------------------------
# 7. Network Interface
# ----------------------------------

resource "azurerm_network_interface" "nic" {
  name                = "nic-nodejs-vm"
  location            = azurerm_resource_group.rg.location
  resource_group_name = azurerm_resource_group.rg.name

  ip_configuration {
    name                          = "internal"
    subnet_id                     = azurerm_subnet.subnet.id
    private_ip_address_allocation = "Dynamic"
    public_ip_address_id          = azurerm_public_ip.public_ip.id
  }
}

# ----------------------------------
# 8. Linux Virtual Machine
# ----------------------------------

resource "azurerm_linux_virtual_machine" "vm" {
  name                = var.vm_name
  computer_name       = var.vm_name
  location            = var.location
  resource_group_name = azurerm_resource_group.rg.name

  size           = var.vm_size
  admin_username = var.admin_username

  network_interface_ids = [
    azurerm_network_interface.nic.id
  ]

  disable_password_authentication = true

  admin_ssh_key {
    username   = var.admin_username
    public_key = file(pathexpand(var.ssh_public_key_path))
  }

  os_disk {
    name                 = "disk-nodejs-vm"
    caching              = "ReadWrite"
    storage_account_type = "Standard_LRS"
    disk_size_gb         = 30
  }

  source_image_reference {
    publisher = "Canonical"
    offer     = "ubuntu-24_04-lts"
    sku       = "server"
    version   = "latest"
  }
}

# ----------------------------------
# 9. Self-hosted CI runner subnet
# ----------------------------------

resource "azurerm_subnet" "runner_subnet" {
  name                 = "subnet-runner"
  resource_group_name  = azurerm_resource_group.rg.name
  virtual_network_name = azurerm_virtual_network.vnet.name
  address_prefixes     = [var.runner_subnet_cidr]
}

# ----------------------------------
# 10. Runner Network Security Group
# ----------------------------------
# Only inbound SSH for management from your own IP. No inbound HTTP/HTTPS
# is needed: the GitHub Actions runner connects outbound to GitHub, and it
# reaches the app VM over the private network (see Allow-SSH-From-Runner-Subnet
# above).

resource "azurerm_network_security_group" "nsg_runner" {
  name                = "nsg-runner-vm"
  location            = azurerm_resource_group.rg.location
  resource_group_name = azurerm_resource_group.rg.name

  security_rule {
    name                       = "Allow-SSH"
    priority                   = 1000
    direction                  = "Inbound"
    access                     = "Allow"
    protocol                   = "Tcp"
    source_port_range          = "*"
    destination_port_range     = "22"
    source_address_prefix      = var.admin_source_cidr
    destination_address_prefix = "*"
  }
}

# ----------------------------------
# 11. Associate NSG with runner subnet
# ----------------------------------

resource "azurerm_subnet_network_security_group_association" "nsg_runner_association" {
  subnet_id                 = azurerm_subnet.runner_subnet.id
  network_security_group_id = azurerm_network_security_group.nsg_runner.id
}

# ----------------------------------
# 12. Runner Public IP
# ----------------------------------
# Needed for outbound internet access (to reach GitHub) and so you can SSH
# in to install/manage the runner service.

resource "azurerm_public_ip" "runner_public_ip" {
  name                = "pip-runner-vm"
  location            = azurerm_resource_group.rg.location
  resource_group_name = azurerm_resource_group.rg.name

  allocation_method = "Static"
  sku               = "Standard"
}

# ----------------------------------
# 13. Runner Network Interface
# ----------------------------------

resource "azurerm_network_interface" "runner_nic" {
  name                = "nic-runner-vm"
  location            = azurerm_resource_group.rg.location
  resource_group_name = azurerm_resource_group.rg.name

  ip_configuration {
    name                          = "internal"
    subnet_id                     = azurerm_subnet.runner_subnet.id
    private_ip_address_allocation = "Dynamic"
    public_ip_address_id          = azurerm_public_ip.runner_public_ip.id
  }
}

# ----------------------------------
# 14. Self-hosted runner Linux Virtual Machine
# ----------------------------------

resource "azurerm_linux_virtual_machine" "runner_vm" {
  name                = var.runner_vm_name
  computer_name       = var.runner_vm_name
  location            = var.location
  resource_group_name = azurerm_resource_group.rg.name

  size           = var.runner_vm_size
  admin_username = var.runner_admin_username

  network_interface_ids = [
    azurerm_network_interface.runner_nic.id
  ]

  disable_password_authentication = true

  admin_ssh_key {
    username   = var.runner_admin_username
    public_key = file(pathexpand(var.runner_ssh_public_key_path))
  }

  os_disk {
    name                 = "disk-runner-vm"
    caching              = "ReadWrite"
    storage_account_type = "Standard_LRS"
    disk_size_gb         = 30
  }

  source_image_reference {
    publisher = "Canonical"
    offer     = "ubuntu-24_04-lts"
    sku       = "server"
    version   = "latest"
  }
}