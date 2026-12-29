# KOT-04 — Configurar exportação OTLP e Secrets

**RFC:** [Integração de métricas do Kong com OpenTelemetry e New Relic](README.md)

**Status:** Pendente

**Responsável proposto:** `infra-oficina-k8s` e plataforma

**Responsável individual:** A definir pela equipe.

**Dependências:** [KOT-03](KOT-03-implantar-collector.md) e conta New Relic

## Objetivo

Configurar o envio das métricas do Collector para a conta e o ambiente corretos no New Relic, protegendo a credencial de ingestão.

## Implementação técnica

1. Definir o endpoint OTLP da região da conta. Usar OTLP/HTTP com Protobuf e HTTPS, conferindo se o exporter da versão fixada espera uma URL base ou o caminho específico `/v1/metrics`.
2. Disponibilizar a chave de ingestão por Secret e referenciá-la na configuração do Collector para preencher o cabeçalho `api-key`. Não gravar seu valor em arquivos versionados.
3. Conectar o exporter, componente que envia os dados, ao processamento de métricas. Definir lotes, timeout, fila e retentativas limitadas, compatíveis com os limites do destino.
4. Validar DNS e saída HTTPS do ambiente. Registrar falhas de envio e autenticação sem imprimir a chave e sem tornar o atendimento da API dependente da exportação.

## Como validar

Gerar tráfego no Kong e localizar as métricas na conta correta, com o ambiente identificado. Em homologação, testar uma credencial inválida e uma interrupção de rede; confirmar diagnóstico visível, continuidade do gateway e retorno do envio após restaurar a configuração.

## Critérios de aceite

- [ ] HTTPS e autenticação funcionam
- [ ] dados chegam ao ambiente correto
- [ ] credencial ausente do Git e dos logs
- [ ] falha de autenticação é identificável.

## Referência técnica

[Requisitos de ingestão OTLP do New Relic](https://docs.newrelic.com/docs/opentelemetry/best-practices/opentelemetry-otlp/).
