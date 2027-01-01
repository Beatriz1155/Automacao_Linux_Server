# `modsecurity.sh` — ModSecurity + OWASP CRS no Apache

Ficheiro: `scripts/modsecurity.sh`

Instala e configura o **ModSecurity** (firewall de aplicação web, WAF) com o **OWASP Core Rule Set** (CRS) no Apache. O ModSecurity inspeciona cada pedido HTTP e bloqueia ataques conhecidos — SQL injection, XSS, path traversal, etc. — antes de chegarem ao PHP.

## Como correr

```bash
sudo ./scripts/modsecurity.sh
```

Tem de ser como root. Não precisa de argumentos.


## O que é o ModSecurity

É um **WAF** (*Web Application Firewall*) — um módulo do Apache que lê cada pedido HTTP e o compara com regras.

- **ModSecurity** → o motor (analisa os pedidos)
- **OWASP CRS** → o conjunto de regras (as assinaturas de ataques conhecidos)

Se um pedido corresponder a uma regra → o ModSecurity responde **403 Forbidden** (ou 406) em vez de o deixar passar.

## O que faz

### 1. Instalação

```bash
install_pkgs mod_security mod_security_crs
```

| Pacote | Para que serve |
|---|---|
| `mod_security` | o módulo do Apache |
| `mod_security_crs` | o OWASP Core Rule Set (as regras) |

### 2. Ativar o módulo

```bash
if [[ -f /etc/httpd/conf.modules.d/10-mod_security.conf ]]; then
  info "Módulo já carregado via 10-mod_security.conf"
else
  aviso "Ficheiro de módulo não encontrado — verifica a instalação."
fi
```

O pacote `mod_security` cria o ficheiro `10-mod_security.conf`, que diz ao Apache para carregar o módulo (`LoadModule security2_module ...`). O script só **verifica** que esse ficheiro existe — se não existir, avisa.

**Porque não se escreve o `LoadModule` à mão?** Porque o pacote já o faz. Escrevê-lo outra vez podia duplicar o carregamento e dar erro.

### 3. Configuração base

```bash
MODSEC_CONF="/etc/httpd/conf.d/mod_security.conf"
backup_file "$MODSEC_CONF"
```

O `backup_file` guarda uma cópia antes de editar (rollback).

```bash
if [[ -f "$MODSEC_CONF" ]]; then
  set_ini "$MODSEC_CONF" "SecRuleEngine" "On"
else
  cat > "$MODSEC_CONF" <<'EOF'
SecRuleEngine On
SecRequestBodyAccess On
SecResponseBodyAccess Off
SecAuditEngine RelevantOnly
SecAuditLog /var/log/httpd/modsec_audit.log
IncludeOptional /etc/httpd/modsecurity.d/*.conf
IncludeOptional /usr/share/mod_security_crs/*.conf
EOF
  ok "Criado $MODSEC_CONF"
fi
```

**Se o ficheiro já existir** → só garante que `SecRuleEngine On` (com `set_ini`, idempotente).
**Se não existir** → cria-o com a configuração completa.

#### O que cada diretiva faz

| Diretiva | Valor | O que faz |
|---|---|---|
| `SecRuleEngine` | `On` | **liga** o ModSecurity (bloqueia). `DetectionOnly` só registava; `Off` desligava |
| `SecRequestBodyAccess` | `On` | inspeciona o **corpo** dos pedidos (POST, formulários) |
| `SecResponseBodyAccess` | `Off` | não inspeciona as respostas (poupa CPU; as regras CRS não precisam) |
| `SecAuditEngine` | `RelevantOnly` | só regista no audit log os pedidos **relevantes** (bloqueados ou com alerta) |
| `SecAuditLog` | `/var/log/httpd/modsec_audit.log` | onde fica o log de auditoria |
| `IncludeOptional .../modsecurity.d/*.conf` | — | carrega as configs do ModSecurity (inclui o `crs-setup.conf`) |
| `IncludeOptional .../mod_security_crs/*.conf` | — | carrega as regras do OWASP CRS |

**O `IncludeOptional`** (em vez de `Include`) não dá erro se não houver ficheiros — é mais seguro.

### 4. Reiniciar o Apache

```bash
restart_if_active httpd
sleep 1
if service_active httpd; then
  ok "Apache ativo com ModSecurity."
else
  erro "Apache não arrancou — verifica: apachectl configtest"
  exit 1
fi
```

- `restart_if_active` → reinicia só se o Apache já estiver ativo (aplica a config nova)
- `sleep 1` → dá tempo ao Apache para arrancar
- Se não arrancar → `erro` com a dica do `apachectl configtest` e **sai**

**Porque é que o `apachectl configtest` é a dica?** Porque se a config do ModSecurity tiver um erro de sintaxe, o Apache não arranca. O `configtest` diz exatamente qual é a linha com erro.

### 5. Testes de proteção (SQLi e XSS)

```bash
IP_PUB="$(curl -s --max-time 10 https://ifconfig.me || echo "127.0.0.1")"
BASE="http://${IP_PUB}"
```

Descobre o IP público; se não houver internet, usa `127.0.0.1` (teste local).

```bash
SQLI="http://${BASE}/?id=1%27%20OR%20%271%27%3D%271"
XSS="http://${BASE}/?q=%3Cscript%3Ealert(1)%3C%2Fscript%3E"
```

São dois **payloads de ataque** codificados em URL:

| Variável | Decodificado | Ataque |
|---|---|---|
| `SQLI` | `?id=1' OR '1'='1` | SQL injection |
| `XSS` | `?q=<script>alert(1)</script>` | Cross-site scripting |

**O `%27` é `'`, o `%20` é espaço, o `%3C` é `<`** — é a codificação URL (percent-encoding).

```bash
for nome_url in "SQLi|$SQLI" "XSS|$XSS"; do
  nome="${nome_url%%|*}"; url="${nome_url#*|}"
  code="$(curl -s -o /dev/null -w '%{http_code}' --max-time 10 "$url" || echo 000)"
  info "Teste $nome -> HTTP $code"
  if [[ "$code" == "403" || "$code" == "406" ]]; then
    ok "$nome bloqueado (HTTP $code)"
    seg_log "MODSECURITY: $nome bloqueado (HTTP $code)"
  else
    aviso "$nome devolveu $code — verifica as regras CRS."
  fi
done
```

**O truque do `|`:** o `for` percorre dois pares `"nome|url"`. Depois:

- `${nome_url%%|*}` → **tudo até ao primeiro `|`** = o nome (`SQLi`)
- `${nome_url#*|}` → **tudo depois do primeiro `|`** = o URL

É uma forma de ter dois valores numa só variável.

**O teste:** faz o pedido com `curl` e guarda o código HTTP.

| Código | Significa |
|---|---|
| `403` | **bloqueado** pelo ModSecurity (Forbidden) |
| `406` | **bloqueado** (Not Acceptable) — algumas regras CRS usam este |
| `200` | passou — as regras não apanharam o ataque |
| `000` | sem resposta — Apache em baixo |

Se 403 ou 406 → `ok` + `seg_log` (regista no log de segurança).
Se não → `aviso` (não `erro` — pode ser que as regras CRS não estejam a ser carregadas, ou o payload não corresponda a nenhuma regra).

```bash
info "Log de auditoria: /var/log/httpd/modsec_audit.log"
ok "Script 06 concluído."
```

## Como testar (para a defesa)

**1. Ver o log de auditoria:**

```bash
sudo tail -50 /var/log/httpd/modsec_audit.log
```

**2. Testar manualmente:**

```bash
curl -i "http://<IP>/?id=1' OR '1'='1"
curl -i "http://<IP>/?q=<script>alert(1)</script>"
```

Deve devolver **403 Forbidden**.

**3. Ver o log de segurança:**

```bash
sudo cat /var/log/seguranca.log | grep MODSECURITY
```

**4. Confirmar que o módulo está carregado:**

```bash
httpd -M | grep security
```

## Verificação

```bash
bash -n scripts/modsecurity.sh
shellcheck scripts/modsecurity.sh
```

## Dependências

- `scripts/lib/common.sh`
- Apache ativo (script `01_instalar.sh`)
- Execução como root

