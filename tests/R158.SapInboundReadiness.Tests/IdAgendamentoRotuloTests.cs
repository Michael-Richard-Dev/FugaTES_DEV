using System.Text.Json;
using FugaTES.Callback.Http;
using FugaTES.Integracao.SAP.Http;

namespace FugaTES.Testes;

/// <summary>
/// IdAgendamento E ROTULO DO GUARDIAN, E VAI EM BRANCO AO SAP.
///
/// Decisao do operador em 08/11/2026: "nao precisa enviar para o SAP essa informacao preenchida,
/// temos que mandar para o SAP mas sempre em branco; ele e uma forma de o pessoal do Guardian se
/// localizar".
///
/// Ate entao o campo era validado como identificador (^[0-9]+$) e DERRUBAVA a pesagem na porta:
/// "Contrato 5" em 07/11 e "ACM-6-D" em 08/11 levaram 400. Duas pessoas diferentes preencheram
/// com texto porque e assim que o campo e usado - nao era dado errado, era regra errada para esta
/// integracao.
/// </summary>
public sealed class IdAgendamentoRotuloTests
{
    /// <summary>
    /// A pesagem real do ticket 0030417, com UMA troca: o IdParceiro vai numerico.
    ///
    /// O original trazia "FU000004", que a nossa regra TAMBEM recusa - outro campo, outra
    /// decisao, ainda pendente com o operador. Este arquivo e sobre o IdAgendamento, e um teste
    /// que falha por dois motivos nao prova nenhum dos dois.
    /// </summary>
    private static string Pesagem(string idAgendamento) => $$"""
    {"SistemaBalanca":"Toledo","DataPesagem":"08/11/2026 11:07:32","TipoPesagem":"E","IdPesagem":"0030417",
     "UsuarioPesagem":"andreia.strapasson","UsuarioClassificacao":"","IdPlanejamento":"","Centro":"3011",
     "IdAgendamento":{{JsonSerializer.Serialize(idAgendamento)}},"IdTransportadora":"14300001",
     "PesoBruto":"45000,0","PesoTara":"10000,0","Material":"7000000",
     "PesoAntesDesconto":"35000,0","PesoAposDesconto":"35000,0",
     "NomeMotorista":"MOTORISTA","CpfMotorista":"00000000000","Placa":"IRY1D70","Observacao":"",
     "to_QualidPes":[{"Tipo":"UMIDADE","ValorAferido":"12,0"}],
     "to_Pesagem":[{"Indice":1,"NrIndiceTotal":1,"ContratoACM":"0000000006","IdParceiro":"0020000091",
       "ParceiroNome":"AGRO PECUARIA FUGA LTDA","ParceiroCpfCnpj":"","IdParceiroEntrega":"0",
       "ParceiroEntregaNome":"","ObservacaoPesagem":"","PercentualDesdobro":"100",
       "PesoAntesDesconto":"35000,0","PesoAposDesconto":"35000,0",
       "ChaveAcessoNFe":"43261089732986000289550010001015591108003515"}]}
    """;

    /// <summary>Os dois textos reais que foram recusados, mais os vizinhos de forma.</summary>
    [Theory]
    [InlineData("ACM-6-D")]      // 08/11/2026
    [InlineData("Contrato 5")]   // 07/11/2026
    [InlineData("")]
    [InlineData("123456")]
    [InlineData("  rotulo com espaco  ")]
    public void O_rotulo_entra_sem_ser_recusado(string rotulo)
    {
        using var doc = JsonDocument.Parse(Pesagem(rotulo));

        var recebida = ToledoPesagemCallbackDto.Deserializar(doc.RootElement);

        Assert.Equal("0030417", recebida.IdPesagem);
    }

    /// <summary>
    /// E AO SAP ELE VAI VAZIO. No SAP o campo e identificador: mandar o rotulo e recusa certa, e
    /// inventar um numero no lugar seria pior - um identificador que nos criamos nao corresponde a
    /// agendamento nenhum.
    /// </summary>
    [Theory]
    [InlineData("ACM-6-D")]
    [InlineData("Contrato 5")]
    [InlineData("123456")]
    public void Ao_sap_o_campo_vai_vazio(string rotulo)
    {
        var preparado = ToledoSapODataPayload.Prepare(Pesagem(rotulo), new("America/Sao_Paulo"));

        using var enviado = JsonDocument.Parse(preparado.Json);
        Assert.Equal("", enviado.RootElement.GetProperty("IdAgendamento").GetString());
        Assert.DoesNotContain(rotulo, preparado.Json, StringComparison.Ordinal);
    }

    /// <summary>
    /// O VALOR ORIGINAL NAO SE PERDE: o documento recebido e gravado como veio do Guardian, e e
    /// dele que a tela e a auditoria leem. Esvaziar e decisao do que ENVIAMOS, nao do que sabemos.
    /// </summary>
    [Fact]
    public void O_documento_recebido_guarda_o_rotulo()
    {
        using var doc = JsonDocument.Parse(Pesagem("ACM-6-D"));

        var recebida = ToledoPesagemCallbackDto.Deserializar(doc.RootElement);

        Assert.Contains("\"IdAgendamento\":\"ACM-6-D\"", recebida.DocumentoJson.Replace(" ", ""),
            StringComparison.Ordinal);
    }

    /// <summary>
    /// Os VIZINHOS continuam identificadores. Afrouxar o IdAgendamento nao podia afrouxar
    /// IdPlanejamento nem IdTransportadora, que seguem ao SAP como identificadores de verdade.
    /// </summary>
    [Theory]
    [InlineData("IdPlanejamento")]
    [InlineData("IdTransportadora")]
    public void Os_vizinhos_continuam_exigindo_digitos(string campo)
    {
        var json = Pesagem("ACM-6-D").Replace($"\"{campo}\":\"", $"\"{campo}\":\"X-", StringComparison.Ordinal);
        using var doc = JsonDocument.Parse(json);

        var erro = Assert.Throws<ArgumentException>(() => ToledoPesagemCallbackDto.Deserializar(doc.RootElement));

        Assert.Equal(campo, erro.ParamName);
    }
}
