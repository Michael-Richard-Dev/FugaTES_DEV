using System.Text.Json;
using FugaTES.Callback.Http;
using FugaTES.Integracao.SAP.Http;

namespace FugaTES.Testes;

/// <summary>
/// A VARREDURA DE 09/11/2026: todo campo identificador da pesagem, de uma vez.
///
/// Em tres dias, tres campos derrubaram pesagem pelo mesmo motivo - o Guardian manda codigo de
/// cadastro alfanumerico e nos validavamos como digitos: IdAgendamento ("ACM-6-D", 07 e 08/11),
/// IdParceiro ("FU000004", 08/11) e IdTransportadora ("FU000002", 09/11). O ultimo passou DUAS
/// vezes, porque a regra existe em duas copias - no receptor e na saida ao SAP - e eu corrigi uma
/// so, afirmando que o campo nem chegava ao SAP.
///
/// O operador entao pediu para varrer todos de uma vez. Esta classe e o resultado, e ela existe
/// para que o quarto campo nao vire a quarta descoberta em producao: cada campo esta listado com
/// a decisao e o MOTIVO, nos dois lados.
/// </summary>
public sealed class VarreduraIdentificadoresGuardianTests
{
    private const string Codigo = "FU000002";

    /// <summary>
    /// Os campos que carregam CODIGO DE CADASTRO DO GUARDIAN. Todos aceitam a forma de codigo.
    /// </summary>
    public static TheoryData<string, string> AceitamCodigo() => new()
    {
        { "IdTransportadora", "o cadastro de transportadoras do Guardian usa codigo alfanumerico" },
        { "Material",         "o ACM ja suporta material alfanumerico (000ABC, MAT-TEST.01)" },
        { "IdPlanejamento",   "vem do Guardian; mesma familia dos outros" },
    };

    /// <summary>
    /// Os que continuam NUMERO, e por que. Abrir qualquer um destes quebraria algo concreto.
    /// </summary>
    public static TheoryData<string, string> ContinuamDigitos() => new()
    {
        { "Centro",      "lista fechada 3011/3008 em CentrosAcm" },
        { "IdPesagem",   "vai ao SAP com PadLeft(10,'0'); padding e operacao de numero" },
        { "ContratoACM", "numero do contrato SAP; a correlacao compara tirando zeros dos dois lados" },
    };

    private static string Pesagem(string campo, string valor)
    {
        const string baseJson = """
        {"SistemaBalanca":"Toledo","DataPesagem":"09/11/2026 13:27:32","TipoPesagem":"S","IdPesagem":"0030426",
         "UsuarioPesagem":"andreia.strapasson","UsuarioClassificacao":"","IdPlanejamento":"","Centro":"3011",
         "IdAgendamento":"ACM-7-C","IdTransportadora":"FU000002",
         "PesoBruto":"30000,0","PesoTara":"10000,0","Material":"7000002",
         "PesoAntesDesconto":"20000,0","PesoAposDesconto":"20000,0",
         "NomeMotorista":"MARCOS PECCIN","CpfMotorista":"00212813005","Placa":"JCT7G06","Observacao":"",
         "to_QualidPes":[{"Tipo":"UMIDADE","ValorAferido":"0,0"}],
         "to_Pesagem":[{"Indice":1,"NrIndiceTotal":1,"ContratoACM":"0000000007","IdParceiro":"20000104",
           "ParceiroNome":"MAURO ANTONIO GOBBI","ParceiroCpfCnpj":"","IdParceiroEntrega":"20000108",
           "ParceiroEntregaNome":"","ObservacaoPesagem":"","PercentualDesdobro":"100",
           "PesoAntesDesconto":"20000,0","PesoAposDesconto":"20000,0","ChaveAcessoNFe":"","Ambiente":"QAS120"}]}
        """;
        using var doc = JsonDocument.Parse(baseJson);
        var node = System.Text.Json.Nodes.JsonNode.Parse(baseJson)!.AsObject();
        if (node.ContainsKey(campo)) node[campo] = valor;
        else node["to_Pesagem"]!.AsArray()[0]!.AsObject()[campo] = valor;
        return node.ToJsonString();
    }

    // ---------- o receptor ----------

    [Theory]
    [MemberData(nameof(AceitamCodigo))]
    public void Receptor_aceita_codigo_do_guardian(string campo, string porque)
    {
        using var doc = JsonDocument.Parse(Pesagem(campo, Codigo));

        var pesagem = ToledoPesagemCallbackDto.Deserializar(doc.RootElement);

        Assert.Equal("0030426", pesagem.IdPesagem);
        Assert.False(string.IsNullOrWhiteSpace(porque));
    }

    [Theory]
    [MemberData(nameof(ContinuamDigitos))]
    public void Receptor_recusa_codigo_onde_o_campo_e_numero(string campo, string porque)
    {
        using var doc = JsonDocument.Parse(Pesagem(campo, Codigo));

        var erro = Assert.Throws<ArgumentException>(() => ToledoPesagemCallbackDto.Deserializar(doc.RootElement));

        Assert.Equal(campo, erro.ParamName);
        Assert.False(string.IsNullOrWhiteSpace(porque));
    }

    // ---------- a saida ao SAP ----------

    [Theory]
    [MemberData(nameof(AceitamCodigo))]
    public void Saida_leva_o_codigo_ao_SAP_como_veio(string campo, string porque)
    {
        var preparado = ToledoSapODataPayload.Prepare(Pesagem(campo, Codigo), new("America/Sao_Paulo"));

        using var json = JsonDocument.Parse(preparado.Json);
        Assert.Equal(Codigo, json.RootElement.GetProperty(campo).GetString());
        Assert.False(string.IsNullOrWhiteSpace(porque));
    }

    [Theory]
    [MemberData(nameof(ContinuamDigitos))]
    public void Saida_recusa_codigo_onde_o_campo_e_numero(string campo, string porque)
    {
        var erro = Assert.Throws<ToledoSapPayloadException>(
            () => ToledoSapODataPayload.Prepare(Pesagem(campo, Codigo), new("America/Sao_Paulo")));

        Assert.Contains(campo.ToUpperInvariant(), erro.Message, StringComparison.Ordinal);
        Assert.False(string.IsNullOrWhiteSpace(porque));
    }

    /// <summary>
    /// CODIGO NAO PODE PARECER NUMERO EM OUTRA FORMA, nos dois lados.
    ///
    /// "7e6" tem forma de codigo e e 7.000.000 para qualquer parser. Um teste de 2026 ja barrava
    /// exatamente esse valor no Material (ToledoReceiptTests), e a varredura de 09/11/2026 quase
    /// o deixou passar - no receptor por abrir o campo, e na saida porque a mesma regra vive numa
    /// SEGUNDA copia, o ToledoBusinessPartnerCode, que nao tinha essa conferencia.
    /// </summary>
    [Theory]
    [InlineData("7e6")]
    [InlineData("1E5")]
    [InlineData("1.5")]
    public void Codigo_com_cara_de_numero_e_recusado_nos_dois_lados(string valor)
    {
        using var doc = JsonDocument.Parse(Pesagem("Material", valor));

        Assert.Throws<ArgumentException>(() => ToledoPesagemCallbackDto.Deserializar(doc.RootElement));
        Assert.Throws<ToledoSapPayloadException>(
            () => ToledoSapODataPayload.Prepare(Pesagem("Material", valor), new("America/Sao_Paulo")));
        // E o numero honesto continua passando.
        Assert.False(FugaTES.Aplicacao.Servicos.Recebimento.ToledoBusinessPartnerCode.IsValid(valor));
        Assert.True(FugaTES.Aplicacao.Servicos.Recebimento.ToledoBusinessPartnerCode.IsValid("7000002"));
    }

    /// <summary>
    /// A ABERTURA NAO VIROU TEXTO LIVRE em campo nenhum: rotulo com espaco continua barrado nos
    /// dois lados, para que uma digitacao na balanca nao entre em silencio como se fosse cadastro.
    /// </summary>
    [Theory]
    [MemberData(nameof(AceitamCodigo))]
    public void Nem_mesmo_os_abertos_aceitam_rotulo(string campo, string porque)
    {
        using var doc = JsonDocument.Parse(Pesagem(campo, "CODIGO COM ESPACO"));

        Assert.Throws<ArgumentException>(() => ToledoPesagemCallbackDto.Deserializar(doc.RootElement));
        Assert.Throws<ToledoSapPayloadException>(
            () => ToledoSapODataPayload.Prepare(Pesagem(campo, "CODIGO COM ESPACO"), new("America/Sao_Paulo")));
        Assert.False(string.IsNullOrWhiteSpace(porque));
    }
}
