# `fail2ban.sh` — Fail2ban para SSH e Apache

Ficheiro: `scripts/fail2ban.sh`

Instala e configura o **Fail2ban** para bloquear automaticamente IPs que tentem entrar por força bruta — no SSH e no Apache. Depois de **3 tentativas falhadas em 10 minutos**, o IP fica bloqueado **1 hora**.

## Como correr

```bash
sudo ./scripts/fail2ban.sh
```

Tem de ser como root. Não precisa de argumentos.

## O que é o Fail2ban

É um serviço que **lê os logs** (neste caso, o `journald` do systemd) e, quando vê um padrão de ataque — por exemplo, 3 logins SSH falhados do mesmo IP —, **adiciona uma regra no firewall** a bloquear esse IP.

É a defesa contra **força bruta** e **bots** que varrem a internet à procura de servidores.

## O que faz

### 1. Instalação

```bash
install_pkgs fail2ban fail2ban-firewalld
```

| Pacote | Para que serve |
|---|---|
| `fail2ban` | o serviço |
| `fail2ban-firewalld` | integração com o `firewalld` — é o que permite ao Fail2ban criar regras no firewall |

### 2. Configuração do `jail.local`

```bash
JAIL="/etc/fail2ban/jail.local"
backup_file "$JAIL"
```

O `jail.local` é onde se definem as **jails** (as regras de bloqueio). O `backup_file` guarda uma cópia antes de o escrever — é o rollback.

```bash
cat > "$JAIL" <<'EOF'
[DEFAULT]
bantime  = 1h
findtime = 10m
maxretry = 3
backend  = systemd
banaction = firewallcmd-rich-rules
destemail = root@localhost
sender    = fail2ban@localhost
action    = %(action_mwl)s
...
EOF
```

**O `<<'EOF'` com aspas** → o conteúdo é escrito **literalmente**, sem o Bash interpretar `%(...)` nem `$`.

#### Secção `[DEFAULT]` — aplica-se a todas as jails

| Diretiva | Valor | O que faz |
|---|---|---|
| `bantime` | `1h` | quanto tempo o IP fica bloqueado |
| `findtime` | `10m` | janela de tempo em que se contam as tentativas |
| `maxretry` | `3` | número de tentativas antes de bloquear |
| `backend` | `systemd` | lê os logs do `journald` (e não de ficheiros) |
| `banaction` | `firewallcmd-rich-rules` | como bloqueia — cria uma **rich rule** no firewalld |
| `destemail` | `root@localhost` | para onde vão os alertas |
| `sender` | `fail2ban@localhost` | remetente dos emails |
| `action` | `%(action_mwl)s` | ação: **m**ail + **w**hois + **l**og (envia email, faz whois ao IP, regista no log) |

**Lê-se o `maxretry`/`findtime`/`bantime`:** "3 tentativas falhadas em 10 minutos → IP bloqueado durante 1 hora".

#### As três jails

| Jail | O que protege | Portas |
|---|---|---|
| `[sshd]` | login SSH | `ssh` (22) |
| `[apache-auth]` | autenticação HTTP (páginas protegidas por password) | `http,https` |
| `[apache-badbots]` | bots que se identificam como scanners (ex.: `nikto`, `sqlmap`) | `http,https` |

Cada uma tem `enabled = true`, `maxretry = 3` e `bantime = 1h`.

> **Nota:** o `jail.local` **substitui** o `jail.conf` (que vem do pacote). É a prática recomendada — o `jail.conf` pode ser atualizado pelo `dnf` sem perder a tua configuração.

### 3. Ativar e iniciar

```bash
systemctl enable --now fail2ban
sleep 1
if service_active fail2ban; then
  ok "fail2ban ativo."
else
  erro "fail2ban não arrancou — vê: journalctl -u fail2ban -n 50"
  exit 1
fi
```

- `enable --now` → ativa no boot e inicia agora
- `sleep 1` → dá um segundo ao serviço para arrancar
- `service_active` → confirma que está mesmo a correr
- Se não arrancar → `erro` com a dica do `journalctl` e **sai** (não continua com o serviço em baixo)

**Porque é que o `sleep 1`?** Porque o `systemctl enable --now` devolve o controlo antes de o serviço estar totalmente pronto. Sem a pausa, o `service_active` podia dar falso negativo.

### 4. Estado das jails

```bash
fail2ban-client status 2>/dev/null || true
fail2ban-client status sshd 2>/dev/null || true
```

Mostra no ecrã:

- `fail2ban-client status` → lista das jails ativas
- `fail2ban-client status sshd` → detalhes da jail `sshd` (IPs bloqueados, tentativas)

O `2>/dev/null` esconde erros e o `|| true` impede que o script aborte se o comando falhar.

### 5. Registo no log de segurança

```bash
seg_log "FAIL2BAN: ativo jails=$(fail2ban-client status 2>/dev/null | grep 'Jail list' | sed 's/.*Jail list:[[:space:]]*//')"
```

Escreve no `/var/log/seguranca.log` quais as jails ativas.

Por partes:

| Parte | O que faz |
|---|---|
| `seg_log "..."` | escreve no log de segurança (sem ecrã, sem cor) |
| `$( ... )` | executa o comando e usa o resultado na string |
| `fail2ban-client status` | lista as jails |
| `grep 'Jail list'` | fica só com a linha `Jail list: apache-auth, apache-badbots, sshd` |
| `sed 's/.*Jail list:[[:space:]]*//'` | apaga tudo até `Jail list:` — fica só os nomes |

**O que fica no log:**

```
[2026-12-31 15:03:00] FAIL2BAN: ativo jails=apache-auth, apache-badbots, sshd
```

```bash
ok "Script 05 concluído."
```

## Como testar (para a defesa)

**1. Ver o estado:**

```bash
sudo fail2ban-client status
sudo fail2ban-client status sshd
```

**2. Simular um ataque SSH** (de outra máquina):

```bash
ssh root@<IP-do-servidor>     # erra a password 3 vezes
```

**3. Ver o bloqueio:**

```bash
sudo fail2ban-client status sshd        # o IP aparece em "Banned IP list"
sudo firewall-cmd --list-rich-rules     # a regra do firewalld
```

**4. Desbloquear (se precisares):**

```bash
sudo fail2ban-client set sshd unbanip 192.168.1.50
```

**5. Ver o log de segurança:**

```bash
sudo cat /var/log/seguranca.log
```

## Verificação

```bash
bash -n scripts/05_fail2ban.sh
shellcheck scripts/05_fail2ban.sh
```

## Dependências

- `scripts/lib/common.sh`
- `firewalld` ativo (script `03_rede_firewall.sh`)
- Execução como root