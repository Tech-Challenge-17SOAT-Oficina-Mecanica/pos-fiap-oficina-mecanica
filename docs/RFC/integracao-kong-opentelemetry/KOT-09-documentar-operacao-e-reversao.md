# KOT-09 — Documentar operação, pipeline e reversão

**RFC:** [Integração de métricas do Kong com OpenTelemetry e New Relic](README.md)

**Status:** Pendente

**Responsável proposto:** `infra-oficina-k8s` e API

**Responsável individual:** A definir pela equipe.

**Dependências:** [KOT-07](KOT-07-configurar-alertas.md) e [KOT-08](KOT-08-validar-carga-e-interrupcoes.md)

## Objetivo

Permitir que a equipe publique, investigue e desfaça a integração de forma reproduzível, sem depender do conhecimento de uma única pessoa.

## Implementação técnica

1. Versionar a configuração do Kong, do Collector e dos recursos de infraestrutura nos repositórios responsáveis. Documentar pré-requisitos e referências aos Secrets, sem seus valores.
2. Incluir na pipeline correspondente a validação dos arquivos e da configuração do Collector usando as versões fixadas. Aplicar mudanças por PR e promover a configuração validada em homologação.
3. Documentar a investigação do fluxo: `/metrics` de cada pod, descoberta dos alvos, processamento, envio, rede/autenticação e chegada ao New Relic. Incluir os links do dashboard e dos alertas.
4. Descrever como trocar a chave de ingestão e verificar o retorno do envio, sem expor a credencial em logs ou evidências.
5. Documentar como restaurar a configuração anterior ou desativar somente a coleta afetada. Preservar rotas, autenticação e componentes compartilhados e orientar o tratamento dos alertas durante a manutenção.

## Como validar

Conferir o guia com outra pessoa da equipe e exercitar a reversão em homologação. Vincular a PR de implementação, o resultado da pipeline e as evidências das KOT-07 e KOT-08, sem segredos.

## Critérios de aceite

- [ ] Configuração promovida por PR/CI/CD
- [ ] guia reproduzível com diagnóstico, rotação e rollback
- [ ] evidências sem segredos vinculadas à entrega.
