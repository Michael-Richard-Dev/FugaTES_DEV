using FugaTES.Aplicacao.Configuracao;
using FugaTES.Persistencia.Consultas.Monitor;
using Npgsql;

namespace FugaTES.Persistencia.Consultas.UnifiedDev;

/// <summary>
/// Veredito de uma tentativa de login, do jeito que ele atravessa a API privada de leitura.
/// <para>
/// A SENHA NUNCA ENTRA AQUI, em nenhuma direcao: nem a digitada, nem a gravada. Quem decide se
/// confere e o servidor, junto do banco; o que viaja de volta e sim/nao e o nome de exibicao.
/// Isso importa porque a senha hoje esta em TEXTO PURO na coluna senha_texto (incremento 008-A1),
/// e um endpoint que devolvesse a linha da tabela entregaria as senhas de todos a quem tem a
/// chave de leitura.
/// </para>
/// </summary>
/// <param name="Codigo">
/// <c>OK</c>, <c>CREDENCIAL_INVALIDA</c> ou <c>USUARIO_INATIVO</c>. Usuario inexistente e senha
/// errada compartilham CREDENCIAL_INVALIDA de proposito: distinguir os dois diz a quem tenta
/// adivinhar quais logins existem.
/// </param>
public sealed record VerificacaoLogin(bool Sucesso, string Codigo, string? NomeUsuario = null);

/// <summary>
/// Quem confere login e senha contra <c>fugates.usuario</c> DO BANCO DESTE AMBIENTE.
/// <para>
/// Interface separada de <see cref="IDevUnifiedReadStore"/> de proposito: a verificacao e opcional
/// na API, e quem nao a configura nao ganha a rota. Juntar as duas obrigaria todo consumidor de
/// leitura a declarar que sabe autenticar.
/// </para>
/// </summary>
public interface IDevUnifiedLoginStore
{
    Task<VerificacaoLogin> VerificarAsync(string login, string senha, CancellationToken ct);
}

/// <summary>
/// Confere o login na mesma postura de todo o resto desta API: transacao READ ONLY imposta pelo
/// banco, guarda de identidade (par banco+papel) antes da primeira consulta, statement_timeout
/// curto. Nenhuma escrita, nem registro de tentativa - gravar exigiria sair do read only.
/// </summary>
public sealed class DevUnifiedLoginStore(NpgsqlDataSource source, string? roleEsperada = null, AmbienteBanco? ambiente = null) : IDevUnifiedLoginStore
{
    public const string CodigoOk = "OK";
    public const string CodigoCredencialInvalida = "CREDENCIAL_INVALIDA";
    public const string CodigoUsuarioInativo = "USUARIO_INATIVO";

    public async Task<VerificacaoLogin> VerificarAsync(string login, string senha, CancellationToken ct)
    {
        await using var connection = await source.OpenConnectionAsync(ct);
        await using var tx = await connection.BeginTransactionAsync(ct);
        try
        {
            await using (var sessao = new NpgsqlCommand("set transaction read only; set local statement_timeout='5s';", connection, tx))
                await sessao.ExecuteNonQueryAsync(ct);

            // A MESMA guarda das outras leituras: o par (banco, papel) tem de ser o do ambiente
            // configurado. Sem ela, um processo apontado para o banco errado autenticaria contra a
            // tabela de OUTRO ambiente - e o operador entraria no desktop certo com o usuario de
            // outro lugar, sem erro nenhum.
            await using (var guarda = MonitorPostgreSqlReadRepository.ComandoIdentidade(roleEsperada, connection, tx, ambiente))
                if (await guarda.ExecuteScalarAsync(ct) is not true)
                    throw new InvalidOperationException("UNIFIED_DEV_DATABASE_IDENTITY_REJECTED");

            await using var comando = new NpgsqlCommand(
                """
                select nome_usuario, ativo, senha_texto
                from fugates.usuario
                where lower(login_usuario) = lower(@login)
                """, connection, tx) { CommandTimeout = 5 };
            comando.Parameters.AddWithValue("login", login.Trim());

            await using var leitor = await comando.ExecuteReaderAsync(ct);
            if (!await leitor.ReadAsync(ct))
                return new(false, CodigoCredencialInvalida);

            var nome = leitor.GetString(0);
            var ativo = leitor.GetBoolean(1);
            var gravada = leitor.GetString(2);

            // Comparacao direta porque a coluna e texto puro. Quando ela virar hash, e ESTA linha
            // que muda - a API, o cliente e a tela nao sabem como a senha e guardada.
            if (!string.Equals(gravada, senha, StringComparison.Ordinal))
                return new(false, CodigoCredencialInvalida);

            // Inativo depois da senha, de proposito: antes dela, a tela diria "usuario inativo" a
            // quem nem sabe a senha, confirmando que o login existe.
            if (!ativo)
                return new(false, CodigoUsuarioInativo);

            return new(true, CodigoOk, nome);
        }
        finally { await tx.RollbackAsync(CancellationToken.None); }
    }
}
