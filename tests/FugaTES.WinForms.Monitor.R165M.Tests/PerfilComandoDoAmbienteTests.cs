using FugaTES.Aplicacao.Configuracao;
using FugaTES.WinForms.ManualRetry;

namespace FugaTES.WinForms.Monitor.R165M.Tests;

/// <summary>
/// A PORTA E A CREDENCIAL DO PERFIL DE COMANDOS SAO DO AMBIENTE DA INSTALACAO.
///
/// O QUE FOI ENCONTRADO EM 10/11/2026, no desktop em uso. O
/// C:\FugaTES_QAS120\FugaTES.retry-command.json era CÓPIA BYTE A BYTE do do DEV110:
///
///   "CommandCredentialFile": "C:\Users\TI\AppData\Local\FugaTES\DEV110\command\COMMAND_BEARER"
///   "Tunnel": { ..., "RemoteCommandPort": 18763 }
///
/// Valido em tudo que se conferia - Enabled, Homologated, SID do operador, validade no futuro -,
/// entao ele CARREGAVA: o botao "Reenviar" do QAS120 abria tunel para o servico do DEV110,
/// autenticava com a credencial do DEV110 e perguntava a ele sobre uma integracao do QAS120. O
/// que impediu o estrago foi aquela integracao nao estar na lista de aprovacoes do DEV - com ela
/// la, o reenvio teria executado contra o BANCO DO DEV110.
///
/// O AMBIENTE NAO VEM DO PERFIL. Se viesse, aquele arquivo declararia DEV110 e passaria: um perfil
/// que mente sobre si mesmo nao pode ser a fonte da verdade sobre si mesmo. Vem da frase de
/// aprovacao da instalacao, que o perfil unificado declara e que ja e conferida contra o canal de
/// leitura.
/// </summary>
public sealed class PerfilComandoDoAmbienteTests
{
    private const string Sid = "S-1-5-21-1842992099-521793823-1132869621-1001";

    private static RetryCommandDesktopProfile Perfil(int porta, string credencial) => new()
    {
        Enabled = true,
        Homologated = true,
        ApprovalReference = "OPERATOR-DEDICATED-COMMAND-20261028",
        OperatorSid = Sid,
        UntilUtc = new DateTimeOffset(2026, 11, 27, 11, 34, 36, TimeSpan.Zero),
        CommandCredentialFile = credencial,
        Tunnel = new()
        {
            Enabled = true,
            Host = "192.168.17.40",
            User = "michael",
            IdentityFile = @"C:\ProgramData\FugaTES\agentic\ssh\fugates-agentic-nt-ti-256",
            KnownHostsFile = @"C:\Users\TI\.ssh\known_hosts",
            RemoteCommandPort = porta
        }
    };

    private static readonly DateTimeOffset Agora = new(2026, 11, 10, 14, 0, 0, TimeSpan.Zero);

    private static string Erro(RetryCommandDesktopProfile perfil, string? ambiente)
        => Assert.Throws<InvalidOperationException>(() =>
            perfil.Validate(Sid, Agora, @"C:\FugaTES_QAS120", @"C:\Users\TI\AppData\Local\FugaTES\QAS120\READ_API_KEY", ambiente)).Message;

    /// <summary>O ARQUIVO REAL do QAS120, exatamente como estava no disco: recusado pela porta.</summary>
    [Fact]
    public void O_perfil_real_do_qas120_copiado_do_dev_e_recusado()
        => Assert.Equal("RETRY_COMMAND_PORT_NOT_OF_ENVIRONMENT",
            Erro(Perfil(18763, @"C:\Users\TI\AppData\Local\FugaTES\DEV110\command\COMMAND_BEARER"), "QAS120"));

    /// <summary>
    /// PORTA CERTA COM CREDENCIAL DO VIZINHO ainda seria autenticar-se como ele - e e um erro mais
    /// sutil, porque a porta "parece" arrumada.
    /// </summary>
    [Fact]
    public void Porta_certa_com_credencial_do_outro_ambiente_e_recusada()
        => Assert.Equal("RETRY_COMMAND_CREDENTIAL_NOT_OF_ENVIRONMENT",
            Erro(Perfil(18766, @"C:\Users\TI\AppData\Local\FugaTES\DEV110\command\COMMAND_BEARER"), "QAS120"));

    /// <summary>
    /// AMBIENTE DESCONHECIDO NAO ABRE. Sem saber de quem e a instalacao nao ha como dizer que a
    /// porta e dela, e "nao sei" nunca pode significar "pode passar".
    /// </summary>
    [Theory]
    [InlineData(null)]
    [InlineData("")]
    [InlineData("QAS999")]
    public void Ambiente_desconhecido_recusa(string? ambiente)
        => Assert.Equal("RETRY_COMMAND_ENVIRONMENT_UNKNOWN",
            Erro(Perfil(18766, @"C:\Users\TI\AppData\Local\FugaTES\QAS120\COMMAND_KEY"), ambiente));

    /// <summary>
    /// O PERFIL DO DEV110 CONTINUA VALIDO SEM MUDANCA NENHUMA: porta 18763 e credencial sob
    /// \DEV110\. A guarda nova nao pede ao operador que mexa no que esta funcionando.
    /// </summary>
    [Fact]
    public void O_perfil_do_dev110_continua_passando()
    {
        var binding = Perfil(18763, @"C:\Users\TI\AppData\Local\FugaTES\DEV110\command\COMMAND_BEARER")
            .Validate(Sid, Agora, @"C:\FugaTES_DEV110", @"C:\Users\TI\AppData\Local\FugaTES\DEV110\READ_API_KEY", "DEV110");

        Assert.Equal(new Uri("http://127.0.0.1:18763"), binding.Endpoint);
    }

    [Theory]
    [InlineData("QAS120", 18766)]
    [InlineData("QAS130", 18767)]
    public void Cada_ambiente_aceita_so_a_sua_porta(string ambiente, int porta)
    {
        var credencial = @"C:\Users\TI\AppData\Local\FugaTES\" + ambiente + @"\COMMAND_KEY";
        var binding = Perfil(porta, credencial)
            .Validate(Sid, Agora, @"C:\FugaTES_" + ambiente, credencial.Replace("COMMAND_KEY", "READ_API_KEY"), ambiente);

        Assert.Equal(new Uri("http://127.0.0.1:" + porta), binding.Endpoint);
        Assert.Equal("RETRY_COMMAND_PORT_NOT_OF_ENVIRONMENT", Erro(Perfil(18763, credencial), ambiente));
    }

    /// <summary>
    /// "ESTA NA PASTA DO AMBIENTE" E SEGMENTO EXATO, nao "o texto aparece no caminho": uma pasta
    /// chamada DEV110-backup nao e a pasta do DEV110, e um caminho que so cite o nome no meio de
    /// outro nome tambem nao.
    /// </summary>
    [Theory]
    [InlineData(@"C:\Users\TI\AppData\Local\FugaTES\QAS120\COMMAND_KEY", "QAS120", true)]
    [InlineData(@"C:\Users\TI\AppData\Local\FugaTES\QAS120\command\k", "QAS120", true)]
    [InlineData(@"C:\Users\TI\AppData\Local\FugaTES\QAS120-backup\k", "QAS120", false)]
    [InlineData(@"C:\Users\TI\AppData\Local\FugaTES\DEV110\k", "QAS120", false)]
    [InlineData(@"C:\QAS120_coisa\k", "QAS120", false)]
    [InlineData(@"relativo\k", "QAS120", false)]
    [InlineData("", "QAS120", false)]
    public void A_pasta_do_ambiente_e_segmento_exato(string caminho, string ambiente, bool esperado)
        => Assert.Equal(esperado, RetryCommandDesktopProfile.CredencialEDoAmbiente(caminho, ambiente));

    /// <summary>
    /// E A FRASE DE APROVACAO RESOLVE O AMBIENTE - e a ponte entre o unified.json e esta guarda.
    /// </summary>
    [Theory]
    [InlineData("FUGATES-UNIFIED-POSTGRESQL-QAS120", "QAS120")]
    [InlineData("FUGATES-UNIFIED-POSTGRESQL-QAS130", "QAS130")]
    public void A_frase_de_aprovacao_diz_o_ambiente(string frase, string ambiente)
        => Assert.Equal(ambiente, LeituraPrivadaIngressos.PorAprovacao(frase)?.Ambiente);

    [Theory]
    [InlineData(null)]
    [InlineData("")]
    [InlineData("FUGATES-UNIFIED-POSTGRESQL-QAS999")]
    public void Frase_desconhecida_nao_resolve_ambiente(string? frase)
        => Assert.Null(LeituraPrivadaIngressos.PorAprovacao(frase));
}
