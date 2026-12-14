# ADR-002 – Utilizar o Kong como API Gateway

**Data:** 08/12/2026

**Status:** Aceita

**Decisão relacionada:** [ADR-001 – Utilizar a AWS como provedora de nuvem](ADR-001-aws-como-provedora-de-nuvem.md)

## Contexto

A API da oficina é exposta diretamente por um Network Load Balancer (NLB), que distribui o tráfego, mas não
entende rotas nem tokens. A validação do JWT e das permissões fica no código da API, então até uma chamada
com token inválido chega a ela e consome processamento.

Com mais unidades e o novo login do cliente por CPF, em uma Lambda, o sistema passa a ter dois destinos: a
API, no EKS, e a função, fora dele. Sem um ponto de entrada comum, teríamos dois endereços para divulgar,
proteger e monitorar.

Precisamos de um API Gateway que:

- ofereça um único endereço para a API e para o login por CPF;
- valide o JWT antes de a requisição chegar à API;
- limite o excesso de chamadas, principalmente no login, para dificultar a tentativa de vários CPFs;
- funcione no Kubernetes e acione a Lambda;
- tenha baixo custo e possa ser mantido por um time de cinco pessoas.

## Decisão

Utilizaremos o **Kong Gateway**, executado no EKS, como ponto de entrada das APIs da oficina. O NLB passará a
encaminhar o tráfego para o Kong, e a API deixará de ser pública.

Escolhemos o Kong por três motivos:

1. **Plugins prontos:** JWT, limite de requisições e integração com Lambda são configurados, não programados.
2. **Portabilidade:** o Kong roda em qualquer Kubernetes, o que reduz a dependência da AWS.
3. **Custo:** a edição gratuita não cobra por requisição e usa os nós que o cluster já tem.

```mermaid
flowchart LR
    U[Unidades e clientes] -->|HTTPS| NLB[Network Load Balancer]
    NLB --> K
    subgraph EKS["Amazon EKS"]
        K[Kong Gateway] -->|demais rotas| API[API da oficina]
    end
    K -->|login por CPF| L[Lambda de autenticação]
```

### Recursos utilizados

| Necessidade | Recurso do Kong | Uso na oficina |
| --- | --- | --- |
| **Roteamento** | Rotas e serviços | Enviar o login por CPF à Lambda e as demais chamadas à API |
| **Autenticação** | Plugin JWT | Barrar tokens inválidos ou vencidos nas rotas protegidas |
| **Segurança** | Plugin Rate Limiting | Limitar as tentativas de login e o excesso de chamadas |
| **Segurança** | TLS | Receber as chamadas por HTTPS, protegendo o CPF e o token |
| **Rastreamento** | Plugin Correlation ID | Dar um ID a cada requisição, para localizá-la no New Relic |
| **Integração** | Plugin AWS Lambda | Acionar a função de autenticação |

O Kong confere se o token é válido. A API continua conferindo **o que cada pessoa pode fazer**, por meio dos
escopos, como `os:ler` e `orcamentos:decidir`.

### Compatibilidade

- **Kubernetes:** o Kong roda como contêiner, pode ter mais de uma cópia e tem sua configuração versionada com
  a infraestrutura. Assim, acompanha o crescimento da API.
- **AWS Lambda:** o plugin chama a função sem que ela precise de um endereço público. Para isso, o Kong precisa
  de permissão no IAM. O fluxo será detalhado na estratégia de integração entre Kong e Lambda.

## Alternativas consideradas

| Critério | Kong | AWS API Gateway | Traefik |
| --- | --- | --- | --- |
| **JWT** | Plugin gratuito, compatível com o HS256 usado pela API | O validador nativo não aceita HS256; exigiria outra Lambda | Plugin próprio só na versão paga |
| **Lambda** | Plugin gratuito | Integração nativa | Sem integração nativa na versão gratuita |
| **Kubernetes** | Roda no cluster | Fica fora; precisa de um VPC Link para acessar a API | Roda no cluster |
| **Limite de requisições** | Plugin gratuito | Nativo | Nativo |
| **Escalabilidade** | Mais cópias no cluster | Automática | Mais cópias no cluster |
| **Custo** | Recursos dos nós | Por requisição | Recursos dos nós |
| **Operação** | Feita pelo time | Feita pela AWS | Feita pelo time |
| **Dependência da AWS** | Baixa | Alta | Baixa |

- **AWS API Gateway:** é o mais simples de operar e, com poucas chamadas, seria barato. Foi descartado porque
  aumentaria a dependência da AWS e exigiria mudar o JWT ou criar mais uma função.
- **Traefik:** é leve e fácil de configurar no Kubernetes. Foi descartado porque a versão gratuita não cobre a
  validação de JWT e a integração com a Lambda.
- **Manter a API exposta pelo NLB:** não teria custo adicional, mas deixaria toda a proteção no código da API e
  não daria um ponto único de entrada.

## Consequências

### Positivas

- As unidades e os clientes usam um só endereço.
- Tokens inválidos e excesso de chamadas são barrados antes de consumir a API e o banco.
- Regras de acesso podem mudar sem alterar o código em Go.
- Cada requisição pode ser rastreada do Kong até a API.
- Em uma troca de nuvem, o gateway pode ser levado junto.

### Negativas

| Limitação | Como lidaremos |
| --- | --- |
| **Ponto único de falha:** sem o Kong, ninguém acessa o sistema | Executar mais de uma cópia e monitorá-las no New Relic |
| **Mais um componente para manter:** configuração, atualizações e plugins ficam com o time | Versionar a configuração e revisá-la por pull request |
| **Consumo do cluster:** o Kong divide os nós com a API | Definir limites de CPU e memória |
| **Edição gratuita:** não tem todos os recursos da versão paga, e versões novas podem exigir licença | Fixar a versão e conferir a licença antes de atualizar |
| **Permissões do AWS Academy:** podem impedir que o Kong acione a Lambda | Testar a chamada antes de implementar o fluxo completo |

Aceitamos essas limitações porque a operação adicional é compensada por uma entrada única, mais segura e menos
dependente da AWS.
