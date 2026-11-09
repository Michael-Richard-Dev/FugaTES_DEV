# Parceiro alfanumérico Guardian/Toledo até SAP

Escopo aprovado pelo operador: correção offline do parceiro de entrega, fallback vazio/zero e validações seguintes até payload SAP, preservando consulta de existência. Claude pausado neste fluxo. Sem deploy, VM, migration, escrita empresarial, POST real, replay, commit ou push.

Reutilizar o mesmo DTO/usecase/lookup OData/provas/payload. Adicionar regra pequena comum para código BP de até10 caracteres, começando com ASCII alfanumérico, demais ASCII alfanumérico/ponto/hífen/sublinhado, sem trim ou mudança de caixa. Letras não recebem padding nem remoção de zeros. Comparação numérica ignora apenas zeros à esquerda, como antes. Preservar todos os códigos originais no JSON e na projeção; consulta usa chave validada.

Entrega explícita deve comprovar BP fornecedor ativo no SAP e enriquecer nome; HTTP inválido não prova inexistência. Vazio/ausente/zero segue regra anterior autorizada: copiar IdParceiro/ParceiroNome originais, sem inventar código ou consulta desnecessária. IdParceiro enviado ao SAP continua derivado do contrato SAP comprovado, inclusive quando alfanumérico. Manter hash/provas/journal e recusar divergência. Não alterar regra de contrato/material/centro numéricos nem reproduções históricas de payload.

A extensão fica em6arquivos focais e helper de domínio, com testes dos erros observados, identificação e filtro GET, recusa real/inválida, idempotência, limite10 e não alteração de históricos numéricos. Novos testes usam documentos sintéticos e transportes .invalid.

Revisão final: incluída a comparação de parceiro no SQL H4 e na reconferência C# de RegistroPesagemToledoPostgreSql, após regressão vermelha que demonstrou casamento falso entre 0FU000004 e FU000004. Esse arquivo adicional foi informado ao operador antes da alteração e estava intacto desde o inventário inicial. Sem alteração do esquema ou execução de SQL. Preservada também a forma histórica de provas com proprietário numérico zero; isso não autoriza novo despacho com proprietário zero.

Bloqueio físico separado: catálogo QAS confirmou CHECK numérico em toledo_pesagem_item.id_parceiro; proposta não executada nas evidências. Publicação e alteração da restrição exigem autorização operacional posterior.
