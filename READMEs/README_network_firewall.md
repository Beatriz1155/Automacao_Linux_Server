# network_firewall.sh

Configura um IP fixo (através do NetworkManager) e abre as portas 22, 80 e 443 no `firewalld`. No fim, faz testes básicos de conectividade.

## Requisitos

- Execução como root
- Ficheiro `lib/common.sh` na pasta `lib/`, ao lado do script
- NetworkManager (`nmcli`), `ip`, `curl` e `ping`
- O `firewalld` é instalado pelo script, através das funções de `lib/common.sh`

## Utilização

```bash
sudo ./network_firewall.sh [--ip IP/PREFIXO] [--gw GATEWAY] [--iface INTERFACE] [--dns DNS]
```

| Opção | Descrição | Por omissão |
|---|---|---|
| `--ip` | Endereço IPv4 com prefixo, p. ex. `192.168.1.50/24` | não altera a rede |
| `--gw` | Gateway, p. ex. `192.168.1.1` | não altera a rede |
| `--iface` | Interface de rede | a da rota por omissão |
| `--dns` | Servidor DNS | mantém a configuração atual |

A rede só é alterada se indicar `--ip` **e** `--gw`. Sem ambos, `--dns` também é ignorado.

### Exemplos

Configurar apenas o firewall:

```bash
sudo ./rede_firewall.sh
```

Definir IP fixo e configurar o firewall:

```bash
sudo ./rede_firewall.sh --ip 192.168.1.50/24 --gw 192.168.1.1 --dns 1.1.1.1
```

## O que faz

1. Obtém o IP público através de `ifconfig.me`.
2. Identifica a interface e a ligação do NetworkManager e, se pedido, aplica o IP fixo.
3. Instala e ativa o `firewalld`, abre as portas 22, 80 e 443 (TCP) de forma permanente e recarrega.
4. Mostra o estado do firewall.
5. Faz ping a `1.1.1.1` e um pedido HTTP ao IP público.

## Antes de executar

- **SSH:** mudar o IP termina a sessão SSH atual. Garanta acesso por consola.
- **Porta SSH diferente de 22:** o script não a abre. Abra-a antes, para não perder o acesso.
- **Prefixo:** indique sempre o prefixo em `--ip` (p. ex. `/24`). Sem ele, o `nmcli` assume `/32`.
- **Outras portas:** o script acrescenta regras, mas não remove serviços ou portas já abertos. Confirme no resultado do passo 4.
- **Zona:** as portas são abertas na zona por omissão do `firewalld`.
- **Regras temporárias:** o recarregamento elimina as regras que não sejam permanentes.

## Limitações

- O redirecionamento de portas no router (NAT) tem de ser feito manualmente.
- O teste HTTP parte da própria máquina, por isso não prova que o servidor está acessível do exterior. Requer um servidor web ativo e, atrás de um router, suporte a NAT loopback.
- Quando o pedido HTTP falha, o código apresentado é `000000` em vez de `000`.
- Uma opção sem valor no fim do comando (p. ex. `--ip`) não é validada e pode deixar o script em ciclo.
- Em cloud, o IP público nem sempre é fixo, ao contrário do que diz a mensagem final do script. Confirme se reservou um IP estático no fornecedor.
