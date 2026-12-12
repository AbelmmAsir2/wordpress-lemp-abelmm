# -*- mode: ruby -*-
# vi: set ft=ruby :
#
# WordPress sobre una pila LEMP en una única máquina Debian 12.
# Autor: Abel Martín Marchena

require "securerandom"

ENV_FILE    = File.join(__dir__, ".env")
ENV_EXAMPLE = File.join(__dir__, ".env.example")

# El fichero .env no se sube al repositorio. Si no existe (por ejemplo, justo
# después de clonar), se genera con una contraseña aleatoria por cada CAMBIAME.
unless File.exist?(ENV_FILE)
  contenido = File.read(ENV_EXAMPLE, encoding: "UTF-8")
                  .gsub('"CAMBIAME"') { "\"#{SecureRandom.alphanumeric(20)}\"" }
  File.binwrite(ENV_FILE, contenido)
end

# Se leen del .env los puertos, para no repetirlos aquí.
variables = File.read(ENV_FILE, encoding: "UTF-8").scan(/^(\w+)="?([^"\r\n]*)"?/).to_h

Vagrant.configure("2") do |config|
  config.vm.box      = "debian/bookworm64"
  config.vm.hostname = "lempAbelMartin"
  config.vm.define "lempAbelMartin"

  # Puertos mapeados. Con host_ip solo se puede entrar desde el propio anfitrión.
  config.vm.network "forwarded_port", guest: 80,  host: variables.fetch("HTTP_PORT").to_i,  host_ip: "127.0.0.1"
  config.vm.network "forwarded_port", guest: 443, host: variables.fetch("HTTPS_PORT").to_i, host_ip: "127.0.0.1"

  # No se necesita carpeta compartida: Vagrant copia los scripts por SSH. Así el
  # despliegue no depende de las Guest Additions ni de rsync.
  config.vm.synced_folder ".", "/vagrant", disabled: true

  config.vm.provider "virtualbox" do |vb|
    vb.name   = "lempAbelMartin"
    vb.memory = 2048
    vb.cpus   = 2
  end

  # El .env se guarda donde solo root puede leerlo (y sin los CR de Windows).
  config.vm.provision "file", source: ENV_FILE, destination: "/tmp/lemp.env"
  config.vm.provision "variables", type: "shell", inline: <<~SHELL
    sed 's/\\r$//' /tmp/lemp.env | install -m 600 -o root -g root /dev/stdin /root/lemp.env
    rm -f /tmp/lemp.env
  SHELL

  # Aprovisionamiento, en orden.
  config.vm.provision "lemp",              type: "shell", path: "provision/lemp.sh"
  config.vm.provision "wordpress",         type: "shell", path: "provision/wordpress.sh"
  config.vm.provision "https",             type: "shell", path: "provision/https.sh"
  config.vm.provision "auditoria-antes",   type: "shell", path: "provision/auditoria.sh", args: ["antes"]
  config.vm.provision "seguridad",         type: "shell", path: "provision/seguridad.sh"
  config.vm.provision "auditoria-despues", type: "shell", path: "provision/auditoria.sh", args: ["despues"]
end
