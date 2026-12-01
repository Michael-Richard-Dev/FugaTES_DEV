using FugaTES.Aplicacao.Consultas.Seguranca;
using FugaTES.WinForms.Autenticacao;
using Npgsql;

namespace FugaTES.WinForms.Seguranca;

/// <summary>
/// Le e grava <c>fugates.usuario</c>, direto no banco do FugaTES.
/// </summary>
/// <remarks>
/// <para>
/// A CONEXAO E REAPROVEITADA, e nao reaberta a cada operacao. A primeira versao abria e fechava
/// por chamada, com o comentario de que "manter tunel de pe entre um cadastro e outro custaria
/// mais do que reabrir". Era falso, e a medicao mostrou o tamanho: cada abertura sobe um processo
/// ssh, e o aperto de mao custa ~740ms nesta rede. Login, abrir a lista, salvar e recarregar eram
/// quatro tuneis - quase quatro segundos de espera que ninguem pediu.
/// </para>
/// <para>
/// Se o tunel morrer, a proxima operacao reabre sozinha: <see cref="ExecutarAsync"/> tenta uma vez,
/// e so na falha descarta e repete. Guardar conexao exige isso - senao a tela passaria a falhar
/// para sempre depois de uma queda de rede, e so fechar o programa resolveria.
/// </para>
/// </remarks>
public sealed class RepositorioUsuariosPostgreSql
{
    // Uma por processo, e nao uma por tela: a de Usuarios e a de Perfis leem a mesma tabela, e
    // duas sessoes abertas seriam dois tuneis para o mesmo lugar.
    private static readonly SemaphoreSlim Porta = new(1, 1);
    private static ConexaoUsuariosPostgreSql.Resultado? aberta;
    private static bool saidaRegistrada;

    /// <summary>
    /// Roda algo na conexao, abrindo-a se preciso e reabrindo UMA vez se ela tiver morrido.
    /// </summary>
    internal static async Task<T> ExecutarAsync<T>(Func<NpgsqlDataSource, Task<T>> operacao, CancellationToken ct)
    {
        for (var tentativa = 0; ; tentativa++)
        {
            NpgsqlDataSource fonte;
            await Porta.WaitAsync(ct).ConfigureAwait(false);
            try
            {
                if (aberta?.Fonte is null)
                {
                    var nova = await ConexaoUsuariosPostgreSql.AbrirAsync(ct).ConfigureAwait(false);
                    if (nova.Motivo is not null) throw new InvalidOperationException(nova.Motivo);
                    aberta = nova;

                    // O ssh e processo FILHO: sem isto ele sobreviveria ao fechamento do desktop
                    // e ficaria segurando a porta local, fazendo a proxima execucao adotar um
                    // tunel orfao. Registrado uma vez so.
                    if (!saidaRegistrada)
                    {
                        saidaRegistrada = true;
                        AppDomain.CurrentDomain.ProcessExit += (_, _) => Fechar();
                    }
                }
                fonte = aberta.Fonte!;
            }
            finally { Porta.Release(); }

            try { return await operacao(fonte).ConfigureAwait(false); }
            catch (Exception erro) when (tentativa == 0 && EhQuedaDeConexao(erro))
            {
                // A conexao morreu entre uma operacao e outra - tunel derrubado, rede caida,
                // servidor reiniciado. Descarta e tenta de novo UMA vez; na segunda, o erro sobe.
                Fechar();
            }
        }
    }

    /// <summary>
    /// A falha e de CONEXAO, e nao do comando? So essas valem retentativa.
    /// </summary>
    /// <remarks>
    /// Erro de dado - violacao de restricao, privilegio faltando - nao melhora repetindo, e
    /// repetir esconderia a causa atras de uma segunda tentativa identica.
    /// </remarks>
    private static bool EhQuedaDeConexao(Exception erro)
        => erro is NpgsqlException { InnerException: System.Net.Sockets.SocketException or IOException }
        || erro is NpgsqlException { IsTransient: true }
        || erro is ObjectDisposedException;

    private static void Fechar()
    {
        var anterior = aberta;
        aberta = null;
        anterior?.Posse?.Dispose();
    }
    /// <summary>Lista os usuarios do ambiente. SEM a senha - ver <see cref="UsuarioSistema"/>.</summary>
    public Task<UsuariosSnapshot> ListarAsync(CancellationToken ct) => ExecutarAsync(async fonte =>
    {
        await using var comando = fonte.CreateCommand(
            "select login_usuario, nome_usuario, ativo, perfil from fugates.usuario order by lower(login_usuario)");
        await using var leitor = await comando.ExecuteReaderAsync(ct).ConfigureAwait(false);
        var lista = new List<UsuarioSistema>();
        while (await leitor.ReadAsync(ct).ConfigureAwait(false))
            lista.Add(new(leitor.GetString(0), leitor.GetString(1), leitor.GetBoolean(2), leitor.GetString(3)));
        return (UsuariosSnapshot)new(lista.Count, lista);
    }, ct);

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

        return await ExecutarAsync(async fonte =>
        {
        await using var conexao = await fonte.OpenConnectionAsync(ct).ConfigureAwait(false);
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
        }, ct);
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
            // A MESMA CONEXAO DAS TELAS, e nao uma propria. O login e a primeira operacao da
            // sessao: deixando o tunel dele de pe, a tela de Usuarios e a de Perfis entram sem
            // pagar outro aperto de mao SSH - eram ~740ms cada, nesta rede.
            return await RepositorioUsuariosPostgreSql.ExecutarAsync(async fonte =>
            {
            await using var comando = fonte.CreateCommand(
                """
                select nome_usuario, ativo, senha_texto, perfil
                from fugates.usuario
                where lower(login_usuario) = lower(@login)
                """);
            comando.Parameters.AddWithValue("login", login.Trim());

            await using var leitor = await comando.ExecuteReaderAsync(ct).ConfigureAwait(false);
            if (!await leitor.ReadAsync(ct).ConfigureAwait(false))
                return new ResultadoLogin(false, "Usuário ou senha inválidos.");

            var nome = leitor.GetString(0);
            var ativo = leitor.GetBoolean(1);
            var gravada = leitor.GetString(2);
            var perfil = leitor.GetString(3);

            // Comparacao direta porque a coluna e texto puro. Quando ela virar hash, e ESTA linha
            // que muda - e a do servidor, em DevUnifiedLoginStore, que tem a mesma nota.
            if (!string.Equals(gravada, senha, StringComparison.Ordinal))
                return new ResultadoLogin(false, "Usuário ou senha inválidos.");

            if (!ativo)
                return new ResultadoLogin(false, "Usuário inativo. Procure o administrador.");

            return new ResultadoLogin(true, string.Empty, nome, perfil);
            }, ct);
        }
        catch (Exception erro)
        {
            return new(false, "Não foi possível consultar os usuários: " +
                (erro is PostgresException pg ? "SQLSTATE_" + pg.SqlState
                 : erro is InvalidOperationException ? erro.Message   // o MOTIVO que ConexaoUsuarios devolveu
                 : erro.GetType().Name));
        }
    }
}
