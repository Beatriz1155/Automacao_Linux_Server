# selinux.sh

Coloca o SELinux em modo `Enforcing`, repõe os contextos do diretório web e gera um relatório das negações registadas.

## Requisitos

- Execução como root
- Ficheiro `lib/common.sh` na pasta `lib/`, ao lado do script
- Distribuição com SELinux (os nomes dos pacotes são os da família RHEL/Fedora)
- SELinux ativo no kernel (`Permissive` ou `Enforcing`)

O script instala `setroubleshoot-server` e `policycoreutils-python-utils`. Se faltar o `getenforce`, instala também `policycoreutils` e `selinux-policy-targeted`.

## Utilização

```bash
sudo ./selinux.sh
```

Não aceita opções.

## O que faz

1. Verifica o estado do SELinux. Se estiver `Disabled`, regista o facto e termina com erro. Se estiver `Permissive`, passa a `Enforcing` e grava a alteração em `/etc/selinux/config`.
2. Instala as ferramentas de análise.
3. Aplica `restorecon` a `/var/www/html` e mostra até 10 linhas da listagem de contextos.
4. Se existir `/var/log/audit/audit.log`, analisa-o com `sealert` e regista o resultado através de `seg_log`.
5. Mostra o estado final.

## Ficheiros

| Ficheiro | Utilização |
|---|---|
| `/etc/selinux/config` | alterado quando o script muda de `Permissive` para `Enforcing` |
| `/var/log/audit/audit.log` | lido para procurar negações |
| `/tmp/sealert.out` | relatório do `sealert` (substituído a cada execução) |

O destino do log de segurança é definido pela função `seg_log`, em `lib/common.sh`.

## Antes de executar

- **Serviços:** em `Enforcing`, o que antes era apenas registado passa a ser bloqueado. Reveja as negações antes de executar em produção.
- **Contextos manuais:** o `restorecon` pode anular contextos atribuídos com `chcon` em `/var/www/html`. Para os manter, defina-os com `semanage fcontext`.
- **SELinux desativado:** ative primeiro em modo `permissive`, agende a reetiquetagem com `touch /.autorelabel` e reinicie. Depois execute o script.

## Limitações

- Se o sistema já estiver em `Enforcing`, o script não verifica `/etc/selinux/config`. O modo pode não se manter após reiniciar.
- Sem negações, a contagem fica com o valor `0` repetido em duas linhas, o que provoca um erro de sintaxe na comparação e parte a linha do log.
- A contagem inclui todas as linhas com `denied` do ficheiro atual, mesmo antigas, e ignora os registos já rodados.
- Os erros do `restorecon` são ocultados.
- O relatório é escrito num caminho previsível em `/tmp`. Como o script corre como root, é preferível uma pasta protegida, como `/root` ou `/var/log`.
