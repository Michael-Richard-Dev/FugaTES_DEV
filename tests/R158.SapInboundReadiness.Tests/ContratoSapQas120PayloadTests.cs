using System.Text.Json;
using FugaTES.Callback.Http;

namespace R158.SapInboundReadiness.Tests;

/// <summary>
/// O PAYLOAD REAL QUE O SAP ENVIOU PARA O QAS120 EM 07/11/2026, contrato 0000000003.
///
/// Ele nunca chegou a nos: o destino do SAP estava passando por um proxy Squid, que devolveu 403 ao
/// SAP antes de encaminhar - o tcpdump na VM nao viu um unico SYN. O 403 nao era nosso.
///
/// Este teste existe para que, quando o caminho de rede for corrigido, a primeira tentativa nao
/// morra por OUTRO motivo. Ele fixa o payload tal como o SAP o monta e prova que ele atravessa a
/// desserializacao, o mapeamento e a guarda de centro. Se o SAP mudar o formato, quebra aqui - e e
/// isso que se quer de um payload de terceiro.
///
/// O que ele NAO cobre: a admissao de rede (CorporatePrivateIngress) e a persistencia, que exigem
/// contexto HTTP e banco.
/// </summary>
public sealed class ContratoSapQas120PayloadTests
{
    // Copiado verbatim do que o SAP enviou. Nao normalizar: o valor do teste esta em ser o original.
    private const string PayloadReal = """
    {
        "Contrato": [
            {
                "SistemaBalanca": "Toledo",
                "NumeroContrato": "0000000003",
                "TipoContrato": "AC3P",
                "DescricaoTipoContrato": "ACM contrato compra de terceiros",
                "DataEmissao": "07/11/2026",
                "DataEntregaInicio": "01/01/2026",
                "DataEntregaFim": "31/12/2026",
                "DiasToler": 0,
                "DataLimiteEntrega": "00/00/0000",
                "StatusContrato": "T",
                "QuantidadeContrato": 100000.0,
                "QuantidadeSaldoDevolucao": 0,
                "IdParceiro": "0020000091",
                "Material": "000000000007000001",
                "TipoPesagem": "E",
                "TabelaQualidadeID": "0000000010",
                "TabelaQualidadeVersao": "001",
                "TabelaQualidadeVersaoValidade": "001",
                "Observacao": "TEST TIME TEC SAP TOLEDO",
                "ValorUnitario": 1.5,
                "Centro": "3008",
                "OperacaoContrato": "10",
                "CentroOpcional": [
                    {
                        "Centro": "3008"
                    }
                ]
            }
        ]
    }
    """;

    private static SapContractInboundHttpDto Ler()
        => JsonSerializer.Deserialize<SapContractInboundHttpDto>(PayloadReal,
            new JsonSerializerOptions(JsonSerializerDefaults.Web))!;

    [Fact]
    public void O_payload_do_sap_desserializa_com_um_contrato()
    {
        var dto = Ler();

        Assert.NotNull(dto.Contrato);
        Assert.Single(dto.Contrato!);
        Assert.NotNull(dto.Contrato!.Single());
    }

    /// <summary>
    /// AS DATAS SAO TEXTO, e e isso que faz "00/00/0000" atravessar.
    ///
    /// O SAP manda data zerada em DataLimiteEntrega quando nao ha limite. Se o DTO as tivesse como
    /// DateTime, o contrato inteiro seria recusado na desserializacao, por um campo que ninguem usa
    /// para decidir nada. Fixar isso aqui impede que alguem "melhore" o tipo e quebre o ingresso.
    /// </summary>
    [Fact]
    public void A_data_zerada_do_sap_atravessa_sem_parsing()
    {
        var item = Ler().Contrato!.Single()!;

        Assert.Equal("00/00/0000", item.DataLimiteEntrega);
        Assert.Equal("07/11/2026", item.DataEmissao);
    }

    /// <summary>
    /// CentroOpcional e propriedade conhecida: se nao fosse, as opcoes padrao do ReadFromJsonAsync
    /// a ignorariam em silencio - mas o DTO a declara, e o centro opcional chega.
    /// </summary>
    [Fact]
    public void O_centro_opcional_e_lido()
    {
        var item = Ler().Contrato!.Single()!;

        Assert.NotNull(item.CentroOpcional);
        Assert.Equal("3008", item.CentroOpcional!.Single().Centro);
    }

    /// <summary>
    /// O snapshot mapeado cai DENTRO do escopo aprovado do QAS120: centro 3008, contrato AC3P,
    /// pesagem de entrada, situacao T e operacao 10. Sao exatamente os campos que as guardas do
    /// fluxo ACM conferem depois.
    /// </summary>
    [Fact]
    public void O_snapshot_mapeado_esta_no_escopo_aprovado()
    {
        var snapshot = SapContractInboundMapper.MapearSnapshot(Ler().Contrato!.Single()!);

        Assert.Equal("0000000003", snapshot.NumeroContrato);
        Assert.Equal("AC3P", snapshot.TipoContrato);
        Assert.Equal("E", snapshot.TipoPesagem);
        Assert.Equal("T", snapshot.StatusContrato);
        Assert.Equal("3008", snapshot.Centro);
        Assert.Equal("10", snapshot.OperacaoContrato);
        // A guarda de centro do ingresso privado do QAS120 aceita 3011 e 3008.
        Assert.True(SapCorporatePrivateIngress.PlantAllowed(snapshot.Centro));
    }

    /// <summary>Centro fora dos dois aprovados e recusado - a guarda tem de ser capaz de negar.</summary>
    [Theory]
    [InlineData("3000")]
    [InlineData("3012")]
    [InlineData(null)]
    public void Centro_fora_do_escopo_e_recusado(string? centro)
        => Assert.False(SapCorporatePrivateIngress.PlantAllowed(centro));
}
