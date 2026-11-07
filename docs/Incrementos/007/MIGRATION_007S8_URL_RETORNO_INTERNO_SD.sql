-- 007S8 - a rota de retorno do SD pode ser http PARA A REDE INTERNA.
--
-- POR QUE ESTA MIGRACAO EXISTE.
--
-- A tabela nasceu em 007S1 com "check (url_retorno like 'https://%')", e a razao era boa: a rota
-- de retorno recebe dado de pesagem.
--
-- Em 07/11/2026, por decisao do operador, o CODIGO passou a aceitar http - a rota de retorno real
-- e o nginx INTERNO da VM (http://192.168.17.40/venda-qas120), que nao tem TLS, e o callback do
-- ACM ja aceitava http no mesmo ingresso. Tres lugares foram afrouxados (MapeadorProtocoloSd,
-- RotasRetornoSd, o instalador do QAS) e o BANCO NAO.
--
-- O efeito foi medido, nao suposto: o motor SD do QAS120 lia a ordem 14/10, montava o protocolo
-- correto - inclusive o campo adicional 1006 = QAS120 -, RESERVAVA a linha, e a reserva e a
-- PRIMEIRA escrita que ele faz. O insert batia nesta restricao e levava 23514. O CriadorProtocoloSd
-- guarda apenas o NOME do tipo da excecao nesse ponto, entao o motor dizia "nada enviado" e seguia
-- para a volta seguinte. Nenhum protocolo nasceu pelo motor em dia nenhum; a unica linha gravada,
-- 13/10, veio do desktop, que ainda mandava a url https do webhook.site.
--
-- A LICAO, e o motivo do comentario que fica na restricao: duas guardas sobre o mesmo valor tem de
-- concordar. Quando discordam, a mais estrita decide em silencio, e o lugar onde ela decide nao e
-- o lugar onde alguem vai procurar.
--
-- A REGRA NOVA E A MESMA DO CODIGO: https para qualquer destino, http apenas para endereco
-- LITERAL da rede interna (10/8, 172.16/12, 192.168/16, 127/8), com porta opcional. Nome de host
-- nao passa, nem um que se pareca com endereco privado ("http://192.168.1.1.exemplo.com").
-- Espelha RotasRetornoSd.EhHttpDaRedeInterna.
--
-- Diferenca conhecida e aceita: esta regra nao confere se cada octeto cabe em 0-255, e a do codigo
-- confere (o Uri recusa a quadra invalida antes de chegar aqui). Endereco impossivel nao e
-- configuravel nem resolve.
--
-- Aplicada na VM por deploy/qas-dev/migrar-url-retorno-sd.sh, que faz a prova funcional. O banco
-- padrao e o fugates_qas; o fugates_dev exige BANCO=fugates_dev explicito.
begin;

set role fugates_qas_owner;  -- fugates_dev_owner no DEV110; ver o script de aplicacao

alter table fugates.protocolo_sd_ordem_venda
  drop constraint if exists ck_protocolo_sd_ordem_venda_url_https;
alter table fugates.protocolo_sd_ordem_venda
  drop constraint if exists ck_protocolo_sd_ordem_venda_url_retorno;

alter table fugates.protocolo_sd_ordem_venda
  add constraint ck_protocolo_sd_ordem_venda_url_retorno
  check (url_retorno like 'https://%'
         or url_retorno ~* '^http://(127\.[0-9]{1,3}\.[0-9]{1,3}\.[0-9]{1,3}|10\.[0-9]{1,3}\.[0-9]{1,3}\.[0-9]{1,3}|192\.168\.[0-9]{1,3}\.[0-9]{1,3}|172\.(1[6-9]|2[0-9]|3[01])\.[0-9]{1,3}\.[0-9]{1,3})(:[0-9]{1,5})?(/|$)');

comment on constraint ck_protocolo_sd_ordem_venda_url_retorno
  on fugates.protocolo_sd_ordem_venda is
  'A rota de retorno leva dado de pesagem: https para qualquer destino, http apenas para endereco literal da rede interna (10/8, 172.16/12, 192.168/16, 127/8), porque o nginx interno da VM nao tem TLS. Espelha RotasRetornoSd.EhHttpDaRedeInterna - alterar uma exige alterar a outra.';

reset role;

commit;
