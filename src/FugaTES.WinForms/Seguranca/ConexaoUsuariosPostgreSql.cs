using System.Net.Sockets;
using FugaTES.Aplicacao.Configuracao;
using FugaTES.WinForms.Runtime;
using Npgsql;

namespace FugaTES.WinForms.Seguranca;

/// <summary>
/// Conexao do cadastro de usuarios do FugaTES com o PostgreSQL, cluster 5433. LE e GRAVA.
/// </summary>
/// <remarks>
/// <para>
/// E O BANCO DO PROPRIO FugaTES, e a tabela <c>fugates.usuario</c> existe so para alguem entrar
/// no sistema. Nada aqui tem relacao com credencial de SAP: aquela vive no servidor, por outro
/// caminho, e esta tela nao a toca.
/// </para>
/// <para>
/// MOLDE COPIADO DO ConexaoSdPostgreSql, e nao inventado. Aquela e a outra conexao de ESCRITA do
/// desktop, e repetir o desenho dela foi deliberado: mesmo arquivo de perfil por fluxo, mesmo
/// tratamento de tunel emprestado, mesma conferencia de identidade antes do primeiro comando.
/// Quem entender uma entende a outra.
/// </para>
/// <para>
/// POR QUE NAO PELA API PRIVADA DE LEITURA. Ela e GET-only por desenho e abre transacao
/// <c>read only</c>; cadastro grava. Em 01/12/2026 esta tela nasceu lendo por ela e com o Salvar
/// desabilitado - o que entregava meia funcionalidade e dependia de publicar release de servidor
/// em cada ambiente. Pela conexao direta a tela funciona nos quatro assim que o papel existir, e
/// nao depende de release nenhuma.
/// </para>
/// </remarks>
public static class ConexaoUsuariosPostgreSql
{
    public const string ArquivoPerfil = "FugaTES.usuario.json";

    /// <summary>Porta remota obrigatoria. O 5432 e o cluster antigo e nao tem esta tabela.</summary>
    public const int PortaRemotaExigida = 5433;

    /// <summary>
    /// O ambiente desta janela. Nulo quando nao identificado - e nulo NAO cai no DEV por omissao:
    /// esta tela grava, e gravar num ambiente que ninguem sabe qual e seria pior do que nao abrir.
    /// </summary>
    public static AmbienteBanco? AmbienteDaJanela => AmbientesBanco.PorNome(AmbienteDesktop.Nome);

    /// <summary>O papel esperado nesta janela, ou nulo quando o ambiente nao foi identificado.</summary>
    public static string? UsuarioExigido => AmbienteDaJanela?.PapelUsuario;

    public sealed record Resultado(NpgsqlDataSource? Fonte, IDisposable? Posse, string? Motivo);

    /// <summary>
    /// Abre a fonte. Devolve o MOTIVO em vez de lancar: a tela precisa dizer ao operador o que
    /// falta - perfil, credencial, papel -, e nao apenas "indisponivel".
    /// </summary>
    public static async Task<Resultado> AbrirAsync(CancellationToken ct)
    {
        DesktopTunnel? tunel = null;
        try
        {
            var caminho = Path.Combine(AppContext.BaseDirectory, ArquivoPerfil);
            if (!File.Exists(caminho))
                return new(null, null, "USUARIO_PERFIL_BANCO_AUSENTE (" + ArquivoPerfil + ")");

            var config = DesktopConfiguration.Load(caminho);
            config.Validar();
            if (config.Ssh.RemoteDatabasePort != PortaRemotaExigida)
                return new(null, null, "USUARIO_PORTA_REMOTA_INVALIDA (esperado " + PortaRemotaExigida + ")");

            // O par banco+papel sai do AMBIENTE DESTA JANELA, e os dois juntos: papel no PostgreSQL
            // e do CLUSTER, entao conferir um sem o outro deixaria passar o banco de um ambiente com
            // a credencial do outro - e as duas credenciais sao validas nos seus bancos, de modo que
            // o cruzamento nao daria erro nenhum.
            if (AmbienteDaJanela is not { } amb)
                return new(null, null, "USUARIO_AMBIENTE_DA_JANELA_NAO_IDENTIFICADO");
            if (config.Database.Username != amb.PapelUsuario)
                return new(null, null, "USUARIO_PAPEL_INVALIDO (esperado " + amb.PapelUsuario + ")");
            if (config.Database.Database != amb.Banco)
                return new(null, null, "USUARIO_BANCO_INVALIDO (esperado " + amb.Banco + " no ambiente " + amb.Nome + ")");

            var senha = WindowsCredentialProvider.ReadPassword(
                config.Database.CredentialTarget, config.Database.Username);

            // Porta ocupada e apenas HIPOTESE de que o tunel certo ja esta de pe: um tunel orfao de
            // outra execucao responde igual e sequestraria a conexao em silencio. A conferencia de
            // identidade logo abaixo e que confirma; se falhar, subimos o nosso em outra porta.
            var porta = config.Database.Port;
            var emprestada = await PortaAtendeAsync(porta, ct).ConfigureAwait(false);
            if (!emprestada)
            {
                tunel = DesktopTunnel.Start(config);
                if (await EsperarPortaAsync(tunel, porta, config.ReadinessSeconds, ct).ConfigureAwait(false) is { } falha)
                { tunel.Dispose(); return new(null, null, falha); }
            }

            var tentativa = await ConectarAsync(config, porta, senha, ct).ConfigureAwait(false);
            if (tentativa.Motivo is not null && emprestada)
            {
                porta = PortaLivre();
                tunel = DesktopTunnel.Start(config with { Database = config.Database with { Port = porta } });
                if (await EsperarPortaAsync(tunel, porta, config.ReadinessSeconds, ct).ConfigureAwait(false) is { } falha)
                { tunel.Dispose(); return new(null, null, falha); }
                tentativa = await ConectarAsync(config, porta, senha, ct).ConfigureAwait(false);
            }

            if (tentativa.Motivo is not null) { tunel?.Dispose(); return new(null, null, tentativa.Motivo); }
            return new(tentativa.Fonte, new Posse(tentativa.Fonte!, tunel), null);
        }
        catch (DesktopStartupException erro) { tunel?.Dispose(); return new(null, null, erro.Code); }
        catch (OperationCanceledException) { tunel?.Dispose(); throw; }
        // O SqlState diz exatamente o que houve e nao e segredo: 28P01 e senha invalida, 3D000 e
        // banco inexistente, 42501 e falta de privilegio. Sem ele tudo vira "indisponivel", e o
        // operador troca a propria senha para resolver um problema de grant.
        catch (PostgresException erro) { tunel?.Dispose(); return new(null, null, "USUARIO_BANCO_SQLSTATE_" + erro.SqlState); }
        catch (Exception erro) { tunel?.Dispose(); return new(null, null, "USUARIO_BANCO_" + erro.GetType().Name); }
    }

    private static async Task<Resultado> ConectarAsync(
        DesktopConfiguration config, int porta, string senha, CancellationToken ct)
    {
        NpgsqlDataSource? fonte = null;
        try
        {
            fonte = NpgsqlDataSource.Create(new NpgsqlConnectionStringBuilder
            {
                Host = config.Database.Host,
                Port = porta,
                Database = config.Database.Database,
                Username = config.Database.Username,
                Password = senha,
                Timeout = 5,
                CommandTimeout = 15,
                IncludeErrorDetail = false,
                ApplicationName = "FugaTES.Desktop.Seguranca.Usuarios",
                // Escrita: o cadastro grava. A de leitura unificada e read only, e e por isso que
                // ela nao serve aqui.
                Options = "-c default_transaction_read_only=off"
            }.ConnectionString);

            // Conferir a identidade ANTES de usar: um perfil trocado nao pode virar escrita no
            // banco errado. A tabela de usuarios existe nos quatro bancos, entao ela sozinha nao
            // distingue ambiente - quem distingue e o par (current_database, current_user).
            await using (var comando = fonte.CreateCommand(
                "select current_database(), current_user, to_regclass('fugates.usuario') is not null"))
            await using (var leitor = await comando.ExecuteReaderAsync(ct).ConfigureAwait(false))
            {
                if (!await leitor.ReadAsync(ct).ConfigureAwait(false))
                    return await DescartarAsync(fonte, "USUARIO_BANCO_SEM_RESPOSTA");
                if (leitor.GetString(0) != config.Database.Database || leitor.GetString(1) != UsuarioExigido)
                    return await DescartarAsync(fonte, "USUARIO_IDENTIDADE_DO_BANCO_DIVERGENTE");
                if (!leitor.GetBoolean(2))
                    return await DescartarAsync(fonte, "USUARIO_TABELA_AUSENTE_NESTE_CLUSTER");
            }

            return new(fonte, null, null);
        }
        catch (OperationCanceledException) { if (fonte is not null) await fonte.DisposeAsync(); throw; }
        catch (PostgresException erro)
        { return await DescartarAsync(fonte, "USUARIO_BANCO_SQLSTATE_" + erro.SqlState); }
        catch (Exception erro)
        { return await DescartarAsync(fonte, "USUARIO_BANCO_" + erro.GetType().Name); }
    }

    private static async Task<Resultado> DescartarAsync(NpgsqlDataSource? fonte, string motivo)
    {
        if (fonte is not null) await fonte.DisposeAsync().ConfigureAwait(false);
        return new(null, null, motivo);
    }

    private static async Task<string?> EsperarPortaAsync(DesktopTunnel tunel, int porta, int segundos, CancellationToken ct)
    {
        var limite = DateTimeOffset.UtcNow.AddSeconds(segundos);
        while (!await PortaAtendeAsync(porta, ct).ConfigureAwait(false))
        {
            if (tunel.HasExited) return "USUARIO_TUNEL_ENCERROU";
            if (DateTimeOffset.UtcNow >= limite) return "USUARIO_TUNEL_SEM_RESPOSTA";
            await Task.Delay(200, ct).ConfigureAwait(false);
        }
        return null;
    }

    private static int PortaLivre()
    {
        var ouvinte = new TcpListener(System.Net.IPAddress.Loopback, 0);
        ouvinte.Start();
        try { return ((System.Net.IPEndPoint)ouvinte.LocalEndpoint).Port; }
        finally { ouvinte.Stop(); }
    }

    private static async Task<bool> PortaAtendeAsync(int porta, CancellationToken ct)
    {
        using var cliente = new TcpClient();
        using var limite = CancellationTokenSource.CreateLinkedTokenSource(ct);
        limite.CancelAfter(TimeSpan.FromSeconds(1));
        try { await cliente.ConnectAsync("127.0.0.1", porta, limite.Token).ConfigureAwait(false); return true; }
        catch (SocketException) { return false; }
        catch (OperationCanceledException) when (!ct.IsCancellationRequested) { return false; }
    }

    // Descarta a fonte e, se for nosso, o tunel. Mesma classe que o SD usa, pela mesma razao.
    private sealed class Posse(NpgsqlDataSource fonte, DesktopTunnel? tunel) : IDisposable
    {
        public void Dispose()
        {
            fonte.Dispose();
            tunel?.Dispose();
        }
    }
}
