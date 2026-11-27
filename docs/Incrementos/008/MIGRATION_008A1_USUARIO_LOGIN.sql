-- FugaTES Incremento 008 Gate 008-A1
-- Tabela de usuarios para a futura tela de login do desktop.
--
-- APLICAR NOS TRES BANCOS: fugates_dev (DEV110), fugates_qas (QAS120) e fugates_qas130 (QAS130).
--
-- A SENHA FICA EM TEXTO PURO, por decisao explicita do usuario em 17/11/2026, para ser trocada
-- depois. Quem tiver leitura nesta tabela le as senhas. A coluna se chama senha_texto justamente
-- para que isso nao passe despercebido no dia em que alguem olhar o schema: quando a troca vier,
-- o caminho e acrescentar senha_hash, migrar e remover esta coluna.

create table if not exists fugates.usuario
(
    codigo_usuario    bigint generated always as identity primary key,
    login_usuario     text        not null,
    nome_usuario      text        not null,
    senha_texto       text        not null,
    ativo             boolean     not null default true,
    criado_em         timestamptz not null default now(),
    atualizado_em     timestamptz null,
    constraint uq_usuario_login unique (login_usuario)
);

comment on table  fugates.usuario              is 'Usuarios da tela de login do desktop FugaTES.';
comment on column fugates.usuario.senha_texto  is 'PROVISORIO: senha em texto puro, a ser substituida por hash.';

-- Carga inicial. ON CONFLICT torna o script repetivel: rodar duas vezes nao duplica nem
-- sobrescreve senha ja trocada manualmente.
insert into fugates.usuario (login_usuario, nome_usuario, senha_texto)
values
    ('admin',      'Administrador', '123456'),
    ('k.queiroz',  'K. Queiroz',    '123456'),
    ('a.vicenzi',  'A. Vicenzi',    '123456'),
    ('f.chiot',    'F. Chiot',      '123456')
on conflict (login_usuario) do nothing;
