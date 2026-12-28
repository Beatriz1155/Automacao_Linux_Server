# `instalar.sh` — Instalação dos serviços principais

Ficheiro: `scripts/instalar.sh`

Instala e arranca a base do projeto: **Apache**, **PHP** e **MariaDB**. É o primeiro script a correr — todos os outros assumem que estes serviços já existem.


## Como correr

```bash
sudo ./scripts/01_instalar.sh
```

Tem de ser como **root** (`check_root`). Se não for, para logo com uma mensagem.


## O que faz (com base no script common.sh)

### 1. Instalação de pacotes

```bash
install_pkgs httpd php php-cli php-mysqlnd php-gd php-xml php-mbstring php-fpm mariadb-server mariadb curl
```

Instala só os que faltam (o `install_pkgs` no script `common.sh` testa com `rpm -q` antes).

| Pacote | Para que serve |
|---|---|
| `httpd` | Apache — o servidor web |
| `php` | PHP base |
| `php-cli` | PHP em linha de comando |
| `php-mysqlnd` | ligação do PHP ao MariaDB |
| `php-gd` | manipulação de imagens |
| `php-xml` | XML/HTML |
| `php-mbstring` | strings multibyte (acentos, UTF-8) |
| `php-fpm` | PHP FastCGI (opcional) |
| `mariadb-server` | o servidor de base de dados |
| `mariadb` | o cliente |
| `curl` | para os testes HTTP |

### 2. Ativar serviços

```bash
enable_start httpd
enable_start mariadb
```

`enable_start` = `systemctl enable --now` + confirma que ficou ativo.

O `php-fpm` só é ativado se estiver instalado:

```bash
if pkg_installed php-fpm; then
  enable_start php-fpm
fi
```

> **Nota:** no CentOS Stream 10 o PHP corre por omissão como módulo do Apache (`php.conf`), por isso o `php-fpm` não é obrigatório.

### 3. Ficheiro de teste `info.php`

```bash
INFO_PHP="/var/www/html/info.php"
```

Cria o ficheiro com `phpinfo()` — **só se ainda não existir**:

```bash
if [[ -f "$INFO_PHP" ]]; then
  aviso "$INFO_PHP já existe — não sobrescrevi."
else
  cat > "$INFO_PHP" <<'EOF'
<?php
phpinfo();
EOF
  chown root:root "$INFO_PHP"
  chmod 644 "$INFO_PHP"
fi
```

- `cat > ... <<'EOF'` → escreve o conteúdo até à linha `EOF`
- `chown root:root` → dono e grupo root
- `chmod 644` → dono lê/escreve, grupo e outros leem

> **O `phpinfo()` mostra toda a configuração do PHP** (versões, módulos, caminhos, variáveis). Serve para diagnosticar, mas **não deve ficar acessível na internet**.

### 4. Contexto SELinux

```bash
if command -v restorecon &>/dev/null; then
  restorecon -Rv /var/www/html >/dev/null 2>&1 || true
fi
```

O SELinux dá a cada ficheiro uma etiqueta (ex.: `httpd_sys_content_t`). O Apache só lê ficheiros com a etiqueta certa. Um ficheiro criado com `cat >` pode ficar com a etiqueta errada → **403 Forbidden**.

O `restorecon` repõe as etiquetas conforme as regras do sistema.

O `if` testa se o comando existe; o `|| true` evita que o script aborte se falhar.

### 5. Verificação local

```bash
LOCAL_CODE="$(curl -s -o /dev/null -w '%{http_code}' http://127.0.0.1/info.php || echo 000)"
```

Faz um pedido HTTP ao próprio servidor e guarda **só o código de resposta**.

| Parte | O que faz |
|---|---|
| `-s` | silencioso |
| `-o /dev/null` | descarta o corpo da resposta |
| `-w '%{http_code}'` | imprime só o código |
| `\|\| echo 000` | se o curl falhar, devolve `000` |

| Código | Significa |
|---|---|
| `200` | tudo bem |
| `403` | proibido — SELinux ou permissões |
| `404` | não encontrado — ficheiro fora de `/var/www/html` |
| `500` | erro do servidor — PHP/Apache mal configurado |
| `000` | sem resposta — Apache em baixo |

Se der 200 → `ok`; se não → `erro`.

### 6. Verificação via IP público

```bash
IP_PUB="$(curl -s --max-time 10 https://ifconfig.me || echo "")"
```

Pergunta ao `ifconfig.me` qual é o IP público da máquina. Se não houver internet, fica vazio → `aviso` e salta o resto.

Se houver IP, faz o mesmo teste mas ao IP público:

```bash
PUB_CODE="$(curl -s -o /dev/null -w '%{http_code}' --max-time 10 "http://${IP_PUB}/info.php" || echo 000)"
```

**Porque é `aviso` e não `erro`?** Porque o acesso externo pode falhar por razões que o script não controla: port forwarding do router, firewall da rede, NAT da VM. O script não pode resolver isso.



### 7. Resumo

```bash
for s in httpd mariadb; do
  printf '  %-10s %s\n' "$s" "$(systemctl is-active "$s" || true)"
done
```

Mostra o estado dos serviços, alinhado:

```
  httpd      active
  mariadb    active
```

O `%-10s` alinha o nome à esquerda em 10 colunas. O `|| true` impede que um serviço `inactive` aborte o script (por causa do `set -e`).

## Verificação

```bash
bash -n scripts/01_instalar.sh 
```

## Dependências

- `scripts/lib/common.sh` — tem de estar em `scripts/lib/`
- CentOS Stream 10 (ou derivada RHEL)
- Execução como root
