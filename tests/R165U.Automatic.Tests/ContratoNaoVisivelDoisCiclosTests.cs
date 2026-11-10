using Xunit;
using FugaTES.Aplicacao.Modelos.Mvp;
using FugaTES.Aplicacao.Servicos.Mvp;

namespace R165U.Automatic.Tests;

/// <summary>
/// O 400 "O CONTRATO NAO FOI ENCONTRADO" TEM DE SOBREVIVER AO SEGUNDO CICLO.
///
/// O QUE ESTA CLASSE IMPEDE, e que aconteceu de verdade. Em 09/11/2026 eu fiz o 400 do Guardian
/// deixar de ser falha definitiva: ele passou a gravar AguardandoDependenciaExterna na etapa
/// R165U_PROTOCOL_BLOCKED, que e reentrante e marca o contrato como JA confirmado, para a passada
/// seguinte retomar direto no protocolo.
///
/// Mas eu mantive o DIGEST DO PROTOCOLO no metadado, e a etapa protocolBlocked AFIRMA que nao
/// existe protocolo: na retomada, o pipeline exige o terceiro campo do metadado VAZIO e devolve
/// R165U_MAPPING_OR_STAGE_CONFLICT quando nao esta. Resultado em 10/11/2026, contrato 14 do
/// QAS120: 400 as 13:40, gravado como dependencia externa; as 13:45 o ciclo seguinte leu a
/// contradicao e declarou RESULTADO_INDETERMINADO - TERMINAL, sem proxima tentativa. Eu troquei
/// "morre como falha definitiva" por "morre como indeterminado", e o operador criou o protocolo a
/// mao de novo.
///
/// E O QUE FALTOU NO TESTE DE ONTEM: eu exercitei o RECONHECIMENTO da recusa e a PRIMEIRA
/// transicao. A invariante que me pegou e verificada na RETOMADA. Teste de uma passada so nao ve
/// maquina de estado.
/// </summary>
public sealed class ContratoNaoVisivelDoisCiclosTests
{
    /// <remarks>
    /// A resposta real do Guardian, byte a byte: {"CodigoContrato":["O contrato nao foi encontrado."]}
    /// com HTTP 400. Aqui o sinal ja vem resolvido porque quem o resolve - RecusaNomeiaContrato -
    /// tem os seus proprios testes; o que esta classe cobre e o que o pipeline FAZ com ele.
    /// </remarks>
    private sealed class Falha400ContratoNaoEncontrado : Exception, IAcmGuardianHttpFailure
    {
        public int HttpStatusCode => 400;
        public string SafeCode => "GUARDIAN_R57_HTTP_400";
        public string? SafeBusinessMessage => "O contrato nao foi encontrado.";
        public bool ResultadoIndeterminado => false;
        public bool ContratoNaoEncontrado => true;
    }

    /// <summary>Um 400 generico, para provar que a mudanca nao afrouxou o resto.</summary>
    private sealed class Falha400DeOutroCampo : Exception, IAcmGuardianHttpFailure
    {
        public int HttpStatusCode => 400;
        public string SafeCode => "GUARDIAN_R57_HTTP_400";
        public string? SafeBusinessMessage => "Codigo do item invalido.";
        public bool ResultadoIndeterminado => false;
        public bool ContratoNaoEncontrado => false;
    }

    [Fact]
    public async Task A_primeira_passada_grava_a_etapa_sem_digest_de_protocolo()
    {
        var f = new AutomaticFixture();
        var (_, claim) = f.Add("9765501");
        f.Rest.Failure = new Falha400ContratoNaoEncontrado();

        var primeiro = await f.Pipeline().ExecutarAsync(claim, default);

        Assert.Equal("GUARDIAN_R57_CONTRATO_AINDA_NAO_VISIVEL", primeiro.ErroCodigo);
        Assert.Equal("R165U_PROTOCOL_BLOCKED", primeiro.Etapa);
        Assert.Equal(StatusFluxoMvp.AguardandoDependenciaExterna, primeiro.Status);
        Assert.Equal("GUARDIAN_REST_HTTP_400", primeiro.ErroCategoria);

        // A INVARIANTE DA ETAPA: o terceiro campo do metadado e o digest do protocolo, e
        // protocolBlocked afirma que protocolo nao existe. Era esta linha que faltava.
        var campos = primeiro.ResultadoFuncional!.Split(':');
        Assert.Equal(4, campos.Length);
        Assert.Equal("U", campos[0]);
        Assert.Equal("", campos[2]);
    }

    [Fact]
    public async Task O_segundo_ciclo_retoma_o_protocolo_em_vez_de_declarar_indeterminado()
    {
        var f = new AutomaticFixture();
        var (_, claim) = f.Add("9765502");
        f.Rest.Failure = new Falha400ContratoNaoEncontrado();

        await f.Pipeline().ExecutarAsync(claim, default);
        var segundo = await f.Pipeline().ExecutarAsync(claim, default);

        Assert.NotEqual("R165U_MAPPING_OR_STAGE_CONFLICT", segundo.ErroCodigo);
        Assert.NotEqual(StatusFluxoMvp.ResultadoIndeterminado, segundo.Status);
        // Tentou o protocolo DE NOVO, e NAO criou o contrato de novo: e o ponto da etapa
        // reentrante. Mandar o contrato duas vezes seria o estrago oposto.
        Assert.Equal(2, f.Rest.Creates);
        Assert.Equal(1, f.Soap.Creates);
    }

    /// <summary>
    /// O DESFECHO QUE O OPERADOR QUER: quando o Guardian passa a ver o contrato, o protocolo sai
    /// sozinho, sem ninguem no Postman. E o unico teste que prova o fim da historia.
    /// </summary>
    [Fact]
    public async Task Quando_o_guardian_passa_a_ver_o_contrato_o_protocolo_sai_sozinho()
    {
        var f = new AutomaticFixture();
        var (_, claim) = f.Add("9765503");
        f.Rest.Failure = new Falha400ContratoNaoEncontrado();

        await f.Pipeline().ExecutarAsync(claim, default);
        f.Rest.Failure = null;                       // o Guardian passou a ver o contrato
        var segundo = await f.Pipeline().ExecutarAsync(claim, default);

        Assert.Equal(StatusFluxoMvp.AguardandoCallback, segundo.Status);
        Assert.Equal("R165U_CONFIRMED", segundo.Etapa);
        Assert.False(string.IsNullOrWhiteSpace(segundo.ProtocoloGuardian));
        Assert.Null(segundo.ErroCodigo);
        Assert.Equal(1, f.Soap.Creates);
    }

    /// <summary>
    /// 400 DE OUTRO CAMPO CONTINUA DEFINITIVO, e com o digest PRESERVADO: a limpeza vale so para a
    /// etapa que afirma nao haver protocolo. Afrouxar aqui transformaria recusa de negocio em laco
    /// infinito contra o Guardian.
    /// </summary>
    [Fact]
    public async Task Quatrocentos_de_outro_campo_continua_definitivo()
    {
        var f = new AutomaticFixture();
        var (_, claim) = f.Add("9765504");
        f.Rest.Failure = new Falha400DeOutroCampo();

        var resultado = await f.Pipeline().ExecutarAsync(claim, default);

        Assert.Equal(StatusFluxoMvp.FalhaNaoReprocessavel, resultado.Status);
        Assert.Equal("R165Y_REST_REJECTED", resultado.Etapa);
        Assert.Equal("GUARDIAN_R57_HTTP_400", resultado.ErroCodigo);
        Assert.NotEqual("", resultado.ResultadoFuncional!.Split(':')[2]);
    }
}
