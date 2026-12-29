# KOT-02 — Habilitar métricas do Kong e proteger o endpoint

**RFC:** [Integração de métricas do Kong com OpenTelemetry e New Relic](README.md)

**Status:** Pendente

**Responsável proposto:** `infra-oficina-k8s`

**Responsável individual:** A definir pela equipe.

**Dependências:** [KOT-01](KOT-01-confirmar-versoes-e-coleta.md) e implantação do Kong

## Objetivo

Disponibilizar as medições de tráfego de cada pod do Kong para a coleta interna, incluindo respostas geradas pelo gateway.

## Implementação técnica

1. Habilitar o plugin Prometheus globalmente na configuração versionada do Kong, conforme a forma de instalação definida na KOT-01.
2. Ativar contagem por status e histogramas de latência. Na versão adotada, conferir parâmetros como `status_code_metrics` e `latency_metrics`; manter detalhamento por consumidor desabilitado.
3. Habilitar a Status API na porta interna acordada e disponibilizar seu `/metrics`. Não criar uma rota pública para esse endpoint nem expor a Admin API no balanceador.
4. Identificar os pods com os labels usados pela descoberta do Collector. Restringir o acesso à porta de métricas com os controles de rede suportados pelo cluster.

## Como validar

Gerar chamadas de sucesso, rejeição por autenticação e limite de chamadas em homologação. Consultar o `/metrics` de cada pod pela rede autorizada e conferir os contadores e histogramas. Verificar que os endpoints administrativos não são acessíveis pela entrada pública.

## Critérios de aceite

- [ ] Cada pod expõe os contadores e histogramas necessários
- [ ] `/metrics` e Admin API não ficam públicos.

## Referência técnica

[Configuração e métricas do plugin Prometheus](https://developer.konghq.com/plugins/prometheus/).
