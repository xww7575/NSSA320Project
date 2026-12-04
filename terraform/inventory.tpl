[linux]
${linux_name} ansible_host=${linux_fqdn}

[windows]
${windows_name} ansible_host=${windows_fqdn}

[windows:vars]
ansible_user=${windows_user}
ansible_password=${windows_password}
ansible_connection=winrm
ansible_port=5986
ansible_winrm_transport=ntlm
ansible_winrm_server_cert_validation=ignore
ansible_winrm_scheme=https
