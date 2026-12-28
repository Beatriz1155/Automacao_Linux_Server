# `common.sh` — biblioteca comum dos scripts

Ficheiro: `scripts/lib/common.sh`

Este ficheiro é uma biblioteca que os outros scripts carregam no início com `source`, e que lhes dá logging, verificações de segurança, backups, rollback e edição idempotente de configurações.

Serve para não repetir as mesmas 40 linhas em cada um dos 12 scripts — princípio **DRY** (*Don't Repeat Yourself*).


## Como se usa

No topo de cada script (ex.: `scripts/03_rede_firewall.sh`):

```bash
#!/usr/bin/env bash
source "$(dirname "$0")/lib/common.sh"

check_root
check_centos

info "A configurar a rede..."
backup_file /etc/firewalld/firewalld.conf
set_ini /etc/my.cnf "max_connections" "100"
install_pkgs httpd mariadb-server
enable_start httpd
```

O `$(dirname "$0")` garante que o caminho é relativo à pasta onde o script está, por isso funciona independentemente de onde é executado.
> **Importante:** o `common.sh` tem de estar em `scripts/lib/`. Se moveres os ficheiros, o `source` falha com `No such file or directory` e todos os scripts param.


## O que a biblioteca dá

### 1. Modo estrito

```bash
set -euo pipefail
```

| Opção | O que faz |
|---|---|
| `-e` | Aborta o script logo que um comando devolva erro |
| `-u` | Usar uma variável não definida é erro |
| `-o pipefail` | Um pipe falha se qualquer comando dele falhar, não só o último |

### 2. Caminhos

| Variável | Valor | Para que serve |
|---|---|---|
| `PROJ_ROOT` | raiz do projeto | Referenciar ficheiros do projeto a partir de qualquer script |
| `LOG_DIR` | `/var/log/projeto` | Pasta dos logs |
| `LOG_FILE` | `/var/log/projeto/setup.log` | Log operacional (o que os scripts vão fazendo) |
| `SEG_LOG` | `/var/log/seguranca.log` | Log separado de eventos de segurança |
| `BACKUP_CFG` | `/var/backups/projeto-config` | Cópias de configs antes de editar |
| `ESTADO_DIR` | `/var/lib/projeto` | Pasta de estado (marcadores de execução) |

### 3. Logging

| Função | Cor | Onde escreve | Quando usar |
|---|---|---|---|
| `info "..."` | azul | ecrã + log | Informação normal |
| `ok "..."` | verde | ecrã + log | Operação concluída com sucesso |
| `aviso "..."` | amarelo | ecrã + log | Situação anómala mas não fatal |
| `erro "..."` | vermelho | ecrã (stderr) + log | Falha |
| `seg_log "..."` | — | `/var/log/seguranca.log` | Eventos de segurança (SELinux, Fail2ban, ModSecurity) |

>Todas as linhas do log levam timestamp no formato `[2026-12-28 15:30:00] [INFO] mensagem`.

### 4. Guardas

| Função | O que faz |
|---|---|
| `check_root` | Aborta se não estiveres como root (`EUID != 0`) |
| `check_centos` | Confirma que o SO é CentOS/RHEL; se não for, avisa mas não bloqueia |

### 5. Backup e rollback

```bash
backup_file /etc/my.cnf      # guarda cópia antes de editar
restore_file /etc/my.cnf     # repõe o backup mais recente
```

O nome do backup é o caminho com as `/` trocadas por `_` mais a data/hora:

```
/var/backups/projeto-config/_etc_my.cnf.20261228-153000
```

Assim nunca há dois backups com o mesmo nome e o `restore_file` escolhe sempre o mais recente (via `ls -1t`).

### 6. Edição idempotente de ficheiros ini

```bash
set_ini /etc/my.cnf "max_connections" "100"
```

- Se a chave já existir, **substitui** a linha.
- Se não existir, **acrescenta** ao fim.
- Correr duas vezes dá o mesmo resultado — é isto que torna os scripts idempotentes.

### 7. Serviços

| Função | O que faz |
|---|---|
| `service_active nome` | Devolve 0 se o serviço estiver ativo (sem output) |
| `enable_start nome` | `systemctl enable --now` + confirma que ficou ativo |
| `restart_if_active nome` | Reinicia só se já estiver ativo (não acorda serviços desligados de propósito) |

### 8. Pacotes

```bash
install_pkgs httpd mariadb-server php
```

Instala **apenas** os pacotes que faltam (verifica com `rpm -q` antes). Se já estiverem todos, não faz nada e devolve 0.

### 9. Trap de erro

```bash
trap 'rc=$?; [[ $rc -ne 0 ]] && erro "Script terminou com erro (código $rc) na linha ${LINENO}."' ERR
```

Quando um comando falha, regista no log a linha exata onde aconteceu e o código de saída. É o que te permite perceber onde é que um script parou sem teres de o correr com `bash -x`.

## Verificação

Antes de correr na VM, valida a sintaxe:

```bash
bash -n scripts/lib/common.sh
```

## Onde é usada

Todos os scripts `01` a `12` e o `python/validar.py` (indiretamente, através dos scripts) dependem desta biblioteca. Se alterarmos uma função aqui, o comportamento muda em todo o projeto.