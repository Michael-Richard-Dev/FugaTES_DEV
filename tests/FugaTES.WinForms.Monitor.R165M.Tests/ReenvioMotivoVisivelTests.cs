using FugaTES.Aplicacao.Consultas.ContratosAcm;
using FugaTES.Persistencia.Consultas.Monitor;
using FugaTES.WinForms.ManualRetry;

namespace FugaTES.WinForms.Monitor.R165M.Tests;

/// <summary>
/// O BOTAO "REENVIAR" DEIXA DE SER MUDO.
///
/// O QUE ACONTECIA. Qualquer falha ao carregar o vinculo de comando - perfil ausente, perfil
/// desligado, ACL recusada, SID diferente, autorizacao vencida, tunel - caia no MESMO cliente
/// somente-leitura com a MESMA frase sobre homologacao. No QAS120 o perfil nem existe (foi
/// removido em 09/11/2026 porque apontava para o DEV110), e o resultado era um botao clicavel que
/// nao fazia nada e nao explicava nada. O operador clicava todas as noites e ia criar o protocolo
/// a mao no Postman.
///
/// O QUE ATRAVESSA E SO CODIGO. Os RETRY_COMMAND_* sao os codigos das proprias guardas: nomeiam a
/// condicao sem revelar caminho, ACL, SID nem credencial. Mensagem de excecao alheia nunca passa,
/// porque ela poderia carregar caminho ou conteudo de arquivo - por isso o codigo generico.
/// </summary>
public sealed class ReenvioMotivoVisivelTests
{
    private static ContratoAcmLeitura Linha(string estado = "FALHA_DEFINITIVA") => new(
        "3011", "0000000013", 1, DateTime.UtcNow, "T", estado, Guid.NewGuid(), "cor", true)
        { Item = null, FonteDados = "SAP_INBOUND_PROVEN" };

    [Fact]
    public async Task Perfil_ausente_diz_que_esta_ausente()
    {
        var diretorio = Path.Combine(Path.GetTempPath(), "fugates-motivo-" + Guid.NewGuid().ToString("N"));
        Directory.CreateDirectory(diretorio);
        try
        {
            using var vinculo = RetryCommandDesktopBinding.Load(diretorio, @"C:\Private\read.key");
            var previa = await vinculo.Client.PreviewAsync(Linha(), default);

            Assert.False(previa.Decision.Eligible);
            Assert.Equal("COMMAND_NOT_HOMOLOGATED", previa.Decision.Code);
            Assert.Contains("RETRY_COMMAND_PROFILE_AUSENTE", previa.Decision.Message, StringComparison.Ordinal);
        }
        finally { Directory.Delete(diretorio, true); }
    }

    [Fact]
    public async Task Perfil_desligado_diz_que_esta_desligado()
    {
        var diretorio = Path.Combine(Path.GetTempPath(), "fugates-motivo-" + Guid.NewGuid().ToString("N"));
        Directory.CreateDirectory(diretorio);
        try
        {
            File.WriteAllText(Path.Combine(diretorio, "FugaTES.retry-command.json"),
                "{\"Enabled\":false,\"CommandCredentialFile\":\"MustNeverBeOpened\"}");
            using var vinculo = RetryCommandDesktopBinding.Load(diretorio, @"C:\Private\read.key");
            var previa = await vinculo.Client.PreviewAsync(Linha(), default);

            Assert.Contains("RETRY_COMMAND_PROFILE_DESLIGADO", previa.Decision.Message, StringComparison.Ordinal);
        }
        finally { Directory.Delete(diretorio, true); }
    }

    /// <summary>
    /// PERFIL LIGADO E INVALIDO cai no codigo da guarda que o recusou, e nao numa frase generica -
    /// e continua falhando FECHADO: o cliente segue somente-leitura.
    /// </summary>
    [Fact]
    public async Task Perfil_ligado_e_invalido_diz_o_codigo_da_guarda()
    {
        var diretorio = Path.Combine(Path.GetTempPath(), "fugates-motivo-" + Guid.NewGuid().ToString("N"));
        Directory.CreateDirectory(diretorio);
        try
        {
            File.WriteAllText(Path.Combine(diretorio, "FugaTES.retry-command.json"),
                "{\"Enabled\":true,\"Homologated\":false,\"CommandCredentialFile\":\"MustNeverBeOpened\"}");
            using var vinculo = RetryCommandDesktopBinding.Load(diretorio, @"C:\Private\read.key");
            var previa = await vinculo.Client.PreviewAsync(Linha(), default);

            Assert.False(vinculo.Client.Configured);
            Assert.Contains("RETRY_COMMAND_PROFILE_REJECTED", previa.Decision.Message, StringComparison.Ordinal);
        }
        finally { Directory.Delete(diretorio, true); }
    }

    /// <summary>
    /// PERFIL ILEGIVEL (JSON malformado) NAO vaza a mensagem da excecao, que poderia carregar
    /// caminho ou conteudo do arquivo. Vira um codigo generico nosso.
    /// </summary>
    [Fact]
    public async Task Perfil_ilegivel_nao_vaza_a_excecao()
    {
        var diretorio = Path.Combine(Path.GetTempPath(), "fugates-motivo-" + Guid.NewGuid().ToString("N"));
        Directory.CreateDirectory(diretorio);
        try
        {
            File.WriteAllText(Path.Combine(diretorio, "FugaTES.retry-command.json"), "{isto nao e json}");
            using var vinculo = RetryCommandDesktopBinding.Load(diretorio, @"C:\Private\read.key");
            var previa = await vinculo.Client.PreviewAsync(Linha(), default);

            Assert.Contains("RETRY_COMMAND_PERFIL_ILEGIVEL", previa.Decision.Message, StringComparison.Ordinal);
            Assert.DoesNotContain(diretorio, previa.Decision.Message, StringComparison.OrdinalIgnoreCase);
            Assert.DoesNotContain("json", previa.Decision.Message, StringComparison.OrdinalIgnoreCase);
        }
        finally { Directory.Delete(diretorio, true); }
    }

    /// <summary>
    /// A PRIMEIRA VALIDACAO: o que os NOSSOS registros sabem do contrato e do protocolo.
    ///
    /// Dito como "nossos registros" de proposito. Protocolo criado a mao no Guardian aparece aqui
    /// como AUSENTE, porque nada nosso o escreveu - e o caso dos contratos 3, 4, 5, 7, 8 e 10 do
    /// QAS120. Afirmar "nao existe" seria dizer do Guardian o que esta leitura nao pode saber.
    /// </summary>
    [Theory]
    [InlineData(null, null, "nenhum codigo de contrato confirmado")]
    [InlineData("20000161", null, "protocolo AUSENTE")]
    [InlineData("20000161", "115", "protocolo 115 vinculados")]
    public async Task A_previa_diz_o_que_os_nossos_registros_sabem(string? codigo, string? protocolo, string esperado)
    {
        var detalhe = new MonitorAcmDetalhe(
            new([], [], []),
            new MonitorAcmDados { CodigoGuardian = codigo, Protocolo = protocolo });
        var cliente = new ReadOnlyAcmManualRetryClient((_, _) => Task.FromResult(detalhe), "RETRY_COMMAND_PROFILE_AUSENTE");

        var previa = await cliente.InspectAsync(Linha(), default);

        Assert.Contains(esperado, previa.Decision.Message, StringComparison.Ordinal);
    }
}
