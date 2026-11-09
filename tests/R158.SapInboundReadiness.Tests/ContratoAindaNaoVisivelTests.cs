using FugaTES.Aplicacao.Servicos.Mvp;

namespace R158.SapInboundReadiness.Tests;

/// <summary>
/// "O CONTRATO NAO FOI ENCONTRADO" E TRANSITORIO, E NAO FALHA DEFINITIVA.
///
/// O QUE ACONTECEU. Em 09/11/2026, no QAS120, tres contratos (7, 8 e 10) ficaram sem protocolo. O
/// motor criava o contrato por SOAP e pedia o protocolo no MESMO ciclo - 8,5 segundos de ponta a
/// ponta no contrato 10 - e o Guardian respondia 400 com
/// {"CodigoContrato":["O contrato nao foi encontrado."]}.
///
/// Como TODO 400 era FalhaNaoReprocessavel, a integracao ia para FALHA_DEFINITIVA: o motor nao
/// tentava mais, e o operador criava o protocolo a mao. Tres vezes. Os MESMOS corpos, postados a
/// mao minutos depois, foram aceitos - protocolos 103, 105, 106 e 107.
///
/// POR QUE DEMOROU A SER ENCONTRADO, que e o que esta classe tambem guarda:
///
///   1. a mensagem estava no journal desde as 12:56 e eu nao a achei - procurei num recorte de
///      dois minutos e depois por prioridade "warning", e o .NET escreve em stdout, que o journal
///      grava como "info". Os dois filtros escondiam a unica linha que importava;
///   2. a frase nao estava na lista de mensagens seguras do sanitizador, entao virava [REDACTED]:
///      a recusa dizia QUAL campo, e nao o que havia nele;
///   3. e a mesma resposta aparecia nos tres contratos, inclusive com numeracoes de campo
///      adicional DIFERENTES - o que provava que a numeracao nunca foi a causa, ao contrario do
///      que o comentario do codigo afirmava com todas as letras.
/// </summary>
public sealed class ContratoAindaNaoVisivelTests
{
    /// <summary>A recusa real do Guardian, nas formas em que ela chega depois do sanitizador.</summary>
    [Theory]
    [InlineData("""{"CodigoContrato":["O contrato não foi encontrado."]}""")]
    [InlineData("""{"CodigoContrato":["[REDACTED]"]}""")]
    [InlineData("""{"codigoContrato":["qualquer coisa"]}""")]
    [InlineData("""{"dadosProtocoloPreCadastro.codigoContrato":["x"]}""")]
    [InlineData("""{"CodigoItem":["x"],"CodigoContrato":["y"]}""")]
    public void Recusa_que_nomeia_o_contrato_e_reconhecida(string corpo)
        => Assert.True(AcmR57Mapping.RecusaNomeiaContrato(400, corpo));

    /// <summary>
    /// NAO E "QUALQUER 400 PODE TENTAR DE NOVO". Recusa que nomeia OUTRO campo continua definitiva:
    /// transformar tudo em transitorio trocaria a morte da integracao por um laco silencioso.
    /// </summary>
    [Theory]
    [InlineData("""{"CodigoItem":["O item não foi encontrado."]}""")]
    [InlineData("""{"CodigoEmissor":["[REDACTED]"]}""")]
    [InlineData("""{"NumeroReferencia":["[REDACTED]"]}""")]
    [InlineData("""{"message":"erro generico"}""")]
    [InlineData("""{"contrato":["nome parecido nao basta"]}""")]
    [InlineData("[]")]
    [InlineData("nao e json")]
    [InlineData("")]
    [InlineData(null)]
    public void Recusa_de_outro_campo_continua_definitiva(string? corpo)
        => Assert.False(AcmR57Mapping.RecusaNomeiaContrato(400, corpo));

    /// <summary>
    /// SO O 400 CONTA. Um 5xx que por acaso nomeie o contrato e INDETERMINADO: nao se sabe se o
    /// protocolo foi criado, e tratar como dependencia externa autorizaria um reenvio que duplica.
    /// </summary>
    [Theory]
    [InlineData(500)]
    [InlineData(502)]
    [InlineData(409)]
    [InlineData(401)]
    [InlineData(0)]
    public void Fora_do_400_o_sinal_nao_vale(int status)
        => Assert.False(AcmR57Mapping.RecusaNomeiaContrato(
            status, """{"CodigoContrato":["O contrato não foi encontrado."]}"""));

    /// <summary>
    /// O PADRAO DA INTERFACE E FALSO. Quem implementa <see cref="IAcmGuardianHttpFailure"/> sem
    /// saber ler a resposta do Guardian nao pode afirmar que a falha e transitoria - afirmar por
    /// omissao transformaria falha definitiva em laco.
    /// </summary>
    [Fact]
    public void Quem_nao_sabe_responder_diz_que_nao()
        => Assert.False(((IAcmGuardianHttpFailure)new FalhaSemCorpo()).ContratoNaoEncontrado);

    private sealed class FalhaSemCorpo : IAcmGuardianHttpFailure
    {
        public int HttpStatusCode => 400;
        public string SafeCode => "GUARDIAN_R57_HTTP_400";
        public string? SafeBusinessMessage => null;
        public bool ResultadoIndeterminado => false;
    }

    /// <summary>
    /// A FRASE DO GUARDIAN DEIXOU DE SER [REDACTED], e isso e conferido no FONTE porque o
    /// sanitizador e interno.
    ///
    /// Ela e frase fixa e nao carrega dado nenhum; mante-la redigida fazia o diagnostico dizer
    /// apenas "o campo CodigoContrato" - que foi o que o operador teve de descobrir sozinho no
    /// Postman, depois de uma tarde.
    /// </summary>
    [Fact]
    public void A_frase_do_guardian_esta_na_lista_de_mensagens_seguras()
    {
        var fonte = File.ReadAllText(Path.Combine(RaizDoRepositorio(),
            "src", "FugaTES.Integracao.Guardian", "GuardianRestR57HttpException.cs"));

        // A forma acentuada vive no fonte como ESCAPE (ã), e nao como caractere: montar a
        // busca por concatenacao evita que o literal deste teste seja interpretado e passe a
        // procurar outra coisa - foi o que aconteceu na primeira versao.
        var acentuada = "O contrato n" + "\\u00e3" + "o foi encontrado";

        Assert.Contains(acentuada, fonte, StringComparison.Ordinal);
        Assert.Contains("O contrato nao foi encontrado", fonte, StringComparison.Ordinal);
    }

    private static string RaizDoRepositorio()
    {
        var diretorio = new DirectoryInfo(AppContext.BaseDirectory);
        while (diretorio is not null && !File.Exists(Path.Combine(diretorio.FullName, "FugaTES.slnx")))
            diretorio = diretorio.Parent;
        return diretorio?.FullName ?? AppContext.BaseDirectory;
    }
}
