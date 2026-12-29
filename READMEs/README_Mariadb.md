# `mariadb.sh` — Configuração segura do MariaDB

Ficheiro: `scripts/mariadb.sh`

Aplica o **hardening** ao MariaDB: define a password do root, remove utilizadores anónimos, apaga a base de dados `test` e confirma que o root só pode ligar-se localmente. É o equivalente ao `mysql_secure_installation`, mas **não-interativo** (corre sozinho, sem perguntas).

## Como correr

A password do root **não está no código** — passa-se por variável de ambiente ou argumento:

```bash
# forma 1 — variável de ambiente (recomendada)
MARIADB_ROOT_PASS='umaPasswordLonga123' sudo -E ./scripts/02_mariadb.sh

# forma 2 — argumento
sudo ./scripts/02_mariadb.sh 'umaPasswordLonga123'
```

Se não passar nada, o script para com erro.

> **Porquê?** Porque se a password estivesse escrita no script, ficava no Git para sempre. Assim cada um usa a sua.

## O que faz

### 1. Ler a password

```bash
ROOT_PASS="${MARIADB_ROOT_PASS:-${1:-}}"
```

Lê a password por ordem de prioridade:

| Forma | Exemplo | Onde fica |
|---|---|---|
| Variável de ambiente | `MARIADB_ROOT_PASS=abc ./mariadb.sh` | `MARIADB_ROOT_PASS` |
| Argumento | `./mariadb.sh abc` | `$1` |
| Nada | `./mariadb.sh` | vazio → erro |

O `${VAR:-valor}` é o **valor por omissão**: se a variável não existir, usa o que vem depois dos `:-`.

```bash
if [[ -z "$ROOT_PASS" ]]; then
  erro "Define a password: MARIADB_ROOT_PASS='...' $0   ou   $0 'password'"
  exit 1
fi
```

`-z` = "está vazio". Se não houver password, avisa e sai.

```bash
if [[ ${#ROOT_PASS} -lt 12 ]]; then
  aviso "Password com menos de 12 caracteres — recomendado >= 12."
fi
```

`${#ROOT_PASS}` = comprimento da password. `-lt 12` = menos de 12 caracteres → **aviso** (não bloqueia, só recomenda).

### 2. Garantir que o MariaDB está ativo

```bash
enable_start mariadb
```

`systemctl enable --now` + confirma que ficou ativo.

### 3. Aplicar a configuração segura

```bash
mariadb --protocol=socket <<SQL
ALTER USER 'root'@'localhost' IDENTIFIED BY '${ROOT_PASS}';
DELETE FROM mysql.user WHERE User='';
DELETE FROM mysql.user WHERE User='root' AND Host NOT IN ('localhost', '127.0.0.1', '::1');
DROP DATABASE IF EXISTS test;
DELETE FROM mysql.db WHERE Db='test' OR Db='test\\_%';
FLUSH PRIVILEGES;
SQL
```

- `--protocol=socket` → liga pelo **socket local**, o que permite entrar como root sem password (só é acessível localmente)
- `<<SQL` → *here-document*: tudo até à linha `SQL` é enviado ao cliente
- **Sem aspas** no `<<SQL` → o `${ROOT_PASS}` é expandido pelo Bash antes de chegar ao MariaDB

| Comando SQL | O que faz |
|---|---|
| `ALTER USER 'root'@'localhost' IDENTIFIED BY ...` | define a password do root local |
| `DELETE FROM mysql.user WHERE User=''` | apaga o utilizador anónimo (risco de segurança) |
| `DELETE FROM mysql.user WHERE User='root' AND Host NOT IN (...)` | apaga root remoto — só fica localhost, 127.0.0.1 e ::1 |
| `DROP DATABASE IF EXISTS test` | apaga a base de dados `test` (por omissão, não serve para nada) |
| `DELETE FROM mysql.db WHERE Db='test' OR Db='test\\_%'` | remove permissões sobre bases `test_*` |
| `FLUSH PRIVILEGES` | recarrega as permissões (sem isto, as alterações só valiam após restart) |

**Sobre o `\\_`:** em SQL o `_` é wildcard; `\_` significa "underscore literal". Como o here-document não tem aspas, o Bash come um `\`, por isso escreve-se `\\_`.

### 4. Validar o login com a nova password

```bash
mariadb -uroot -p"${ROOT_PASS}" -e "SELECT User,Host FROM mysql.user;" >/dev/null 2>&1 \
  && ok "Login root local validado com a nova password." \
  || { erro "Não foi possível autenticar com a nova password."; exit 1; }
```

Testa se a password nova funciona de facto. Se falhar, **para o script** — os scripts seguintes precisam de aceder à base de dados.

- `-p"${ROOT_PASS}"` → sem espaço entre `-p` e a password (é obrigatório)
- `>/dev/null 2>&1` → esconde o output; só interessa o código de saída
- `&&` → se correu bem, `ok`
- `||` → se falhou, `erro` + `exit 1`

### 5. Verificar o `bind-address`

```bash
if grep -qE '^[[:space:]]*bind-address' /etc/my.cnf.d/mariadb-server.cnf 2>/dev/null; then
  info "bind-address já definido em /etc/my.cnf.d/mariadb-server.cnf"
else
  info "bind-address não explícito — o MariaDB usa 127.0.0.1 por omissão (aceitável)."
fi
```

O `bind-address` diz em que interface o MariaDB aceita ligações:

- `127.0.0.1` → só local (mais seguro)
- `0.0.0.0` → qualquer sítio

Por omissão o MariaDB já escuta só em `127.0.0.1`, por isso o script só **informa** se a diretiva está explícita ou não — não a altera.

### 6. Estado final

```bash
mariadb -uroot -p"${ROOT_PASS}" -e "SELECT VERSION() AS versao;" 2>/dev/null || true
ok "Script mariadb concluído."
```

Mostra a versão do MariaDB e termina.

## O que fica depois de correr

| Antes | Depois |
|---|---|
| root sem password | root com password de 12+ caracteres |
| utilizador anónimo `''` | apagado |
| root acessível de qualquer host | só de localhost / 127.0.0.1 / ::1 |
| base de dados `test` | apagada |
| permissões sobre `test_%` | apagadas |


## Verificação

```bash
bash -n scripts/02_mariadb.sh
shellcheck scripts/02_mariadb.sh
```

## Dependências

- `scripts/lib/common.sh`
- MariaDB instalado (script `instalar.sh`)
- Execução como root
