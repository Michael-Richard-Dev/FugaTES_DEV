-- FugaTES Incremento 008 Gate 008-A1 — ROLLBACK
-- Desfaz MIGRATION_008A1_USUARIO_LOGIN.sql.
--
-- Remove a tabela INTEIRA, inclusive usuarios criados depois da carga inicial. Se a tela de login
-- ja estiver em uso quando isto rodar, os cadastros se perdem: conferir antes.

drop table if exists fugates.usuario;
