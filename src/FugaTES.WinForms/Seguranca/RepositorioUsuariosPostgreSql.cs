using FugaTES.Aplicacao.Consultas.Seguranca;
using FugaTES.WinForms.Autenticacao;
using Npgsql;

namespace FugaTES.WinForms.Seguranca;

/// <summary>
/// Le e grava <c>fugates.usuario</c>, direto no banco do FugaTES.
/// </summary>
/// <remarks>
/// Uma conexao por operacao, e nao uma guardada aberta: a tela de usuarios e usada aos poucos, e
/// manter tunel e sessao de pe entre um cadastro e outro custaria mais do que reabrir. O login,
/// que acontece uma vez, segue o mesmo caminho.
/// </remarks>
public sealed class RepositorioUsuariosPostgreSql
{
    /// <summary>Lista os usuarios do ambiente. SEM a senha - ver <see cref="UsuarioSistema"/>.</summary>
    public async Task<UsuariosSnapshot> ListarAsync(CancellationToken ct)
    {
        var aberta = await ConexaoUsuariosPostgreSql.AbrirAsync(ct).ConfigureAwait(false);
        if (aberta.Motivo is not null) throw new InvalidOperationException(aberta.Motivo);
        using var posse = aberta.Posse;
        await using var comando = aberta.Fonte!.CreateCommand(
            "select login_usuario, nome_usuario, ativo, perfil from fugates.usuario order by lower(login_usuario)");
        await using var leitor = await comando.ExecuteReaderAsync(ct).ConfigureAwait(false);
        var lista = new List<UsuarioSistema>();
        while (await leitor.ReadAsync(ct).ConfigureAwait(false))
            lista.Add(new(leitor.GetString(0), leitor.GetString(1), leitor.GetBoolean(2), leitor.GetString(3)));
        return new(lista.Count, lista);
    }

    /// <summary>
    /// Grava um usuario: atualiza se o login ja existir, insere se nao.
    /// </summary>
    /// <param name="senhaNova">
    /// VAZIA mantem a senha atual. E por isso que a tela mostra o campo em branco ao escolher
    /// alguem: ela nao sabe a senha gravada e nao deve saber. Sem esta regra, abrir um usuario e
    /// salvar outra coisa - o nome, o ativo - apagaria a senha dele sem ninguem pedir.
    /// </param>
    /// <returns>Texto curto do que foi feito, para a tela dizer ao operador.</returns>
    public async Task<string> SalvarAsync(UsuarioSistema usuario, string senhaNova, CancellationToken ct)
    {
        var login = usuario.Login.Trim();
        if (login.Length == 0) throw new ArgumentException("Informe o login.");
        if (usuario.Nome.Trim().Length == 0) throw new ArgumentException("Informe o nome.");

        // O PERFIL E CONFERIDO AQUI TAMBEM, e nao so pela restricao do banco. A restricao protege
        // o dado; esta linha protege o OPERADOR: um valor fora da lista voltaria do PostgreSQL
        // como "new row violates check constraint usuario_perfil_conhecido", que diz o nome da
        // restricao e nao o que fazer. Aqui ele vira "Perfil invalido: X", com a lista junto.
        if (!PerfisAcesso.Conhecido(usuario.Perfil))
            throw new ArgumentException(
                "Perfil inválido: " + (usuario.Perfil ?? "(vazio)") +
                ". Use um de: " + string.Join(", ", PerfisAcesso.Todos) + ".");

        var aberta = await ConexaoUsuariosPostgreSql.AbrirAsync(ct).ConfigureAwait(false);
        if (aberta.Motivo is not null) throw new InvalidOperationException(aberta.Motivo);
        using var posse = aberta.Posse;
        await using var conexao = await aberta.Fonte!.OpenConnectionAsync(ct).ConfigureAwait(false);
        await using var tx = await conexao.BeginTransactionAsync(ct).ConfigureAwait(false);

        // UPDATE primeiro e INSERT so quando ele nao achou ninguem. Nao uso ON CONFLICT porque
        // isso exigiria uma restricao unica em login_usuario que eu nao conferi existir - e
        // depender de uma restricao que talvez nao exista falharia com uma mensagem sobre indice,
        // e nao sobre cadastro.
        await using (var atualizar = new NpgsqlCommand(
            senhaNova.Length == 0
                ? """
                  update fugates.usuario set nome_usuario=@nome, ativo=@ativo, perfil=@perfil
                  where lower(login_usuario)=lower(@login)
                  """
                : """
                  update fugates.usuario set nome_usuario=@nome, ativo=@ativo, perfil=@perfil, senha_texto=@senha
                  where lower(login_usuario)=lower(@login)
                  """, conexao, tx))
        {
            atualizar.Parameters.AddWithValue("login", login);
            atualizar.Parameters.AddWithValue("nome", usuario.Nome.Trim());
            atualizar.Parameters.AddWithValue("ativo", usuario.Ativo);
            atualizar.Parameters.AddWithValue("perfil", usuario.Perfil);
            if (senhaNova.Length > 0) atualizar.Parameters.AddWithValue("senha", senhaNova);
            if (await atualizar.ExecuteNonQueryAsync(ct).ConfigureAwait(false) > 0)
            {
                await tx.CommitAsync(ct).ConfigureAwait(false);
                return "Usuário " + login + " atualizado.";
            }
        }

        // Usuario novo PRECISA de senha: inserir com senha vazia criaria uma conta que entra com
        // nada digitado no campo.
        if (senhaNova.Length == 0)
        {
            await tx.RollbackAsync(ct).ConfigureAwait(false);
            throw new ArgumentException("Usuário novo precisa de senha.");
        }

        await using (var inserir = new NpgsqlCommand(
            """
            insert into fugates.usuario (login_usuario, nome_usuario, ativo, perfil, senha_texto)
            values (@login, @nome, @ativo, @perfil, @senha)
            """, conexao, tx))
        {
            inserir.Parameters.AddWithValue("login", login);
            inserir.Parameters.AddWithValue("nome", usuario.Nome.Trim());
            inserir.Parameters.AddWithValue("ativo", usuario.Ativo);
            inserir.Parameters.AddWithValue("perfil", usuario.Perfil);
            inserir.Parameters.AddWithValue("senha", senhaNova);
            await inserir.ExecuteNonQueryAsync(ct).ConfigureAwait(false);
        }

        await tx.CommitAsync(ct).ConfigureAwait(false);
        return "Usuário " + login + " cadastrado.";
    }
}

/// <summary>
/// Confere usuario e senha direto no banco do FugaTES.
/// </summary>
/// <remarks>
/// <para>
/// E A AUTENTICACAO DO FugaTES, e nao do SAP: serve para alguem entrar no sistema, e a credencial
/// de SAP vive no servidor, por outro caminho, sem relacao com esta.
/// </para>
/// <para>
/// A ORDEM DAS CONFERENCIAS E A MESMA DO SERVIDOR, e ela importa: senha primeiro, ativo depois.
/// Ao contrario, a tela diria "usuario inativo" a quem nem sabe a senha, confirmando que o login
/// existe. E usuario inexistente e senha errada devolvem a MESMA mensagem, pelo mesmo motivo.
/// </para>
/// </remarks>
public sealed class AutenticadorUsuarioBanco : IAutenticadorUsuario
{
    public async Task<ResultadoLogin> AutenticarAsync(string login, string senha, CancellationToken ct = default)
    {
        if (string.IsNullOrWhiteSpace(login) || string.IsNullOrEmpty(senha))
            return new(false, "Informe usuário e senha.");

        try
        {
            var aberta = await ConexaoUsuariosPostgreSql.AbrirAsync(ct).ConfigureAwait(false);
            // Falha de infraestrutura NAO pode parecer senha errada: quem opera ficaria tentando
            // de novo sem chance de acertar. O codigo vai junto porque e ele que diz o que fazer.
            if (aberta.Motivo is not null)
                return new(false, "Não foi possível consultar os usuários: " + aberta.Motivo);
            using var posse = aberta.Posse;

            await using var comando = aberta.Fonte!.CreateCommand(
                """
                select nome_usuario, ativo, senha_texto, perfil
                from fugates.usuario
                where lower(login_usuario) = lower(@login)
                """);
            comando.Parameters.AddWithValue("login", login.Trim());

            await using var leitor = await comando.ExecuteReaderAsync(ct).ConfigureAwait(false);
            if (!await leitor.ReadAsync(ct).ConfigureAwait(false))
                return new(false, "Usuário ou senha inválidos.");

            var nome = leitor.GetString(0);
            var ativo = leitor.GetBoolean(1);
            var gravada = leitor.GetString(2);
            var perfil = leitor.GetString(3);

            // Comparacao direta porque a coluna e texto puro. Quando ela virar hash, e ESTA linha
            // que muda - e a do servidor, em DevUnifiedLoginStore, que tem a mesma nota.
            if (!string.Equals(gravada, senha, StringComparison.Ordinal))
                return new(false, "Usuário ou senha inválidos.");

            if (!ativo)
                return new(false, "Usuário inativo. Procure o administrador.");

            return new(true, string.Empty, nome, perfil);
        }
        catch (Exception erro)
        {
            return new(false, "Não foi possível consultar os usuários: " +
                (erro is PostgresException pg ? "SQLSTATE_" + pg.SqlState : erro.GetType().Name));
        }
    }
}
