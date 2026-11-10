using System.Text.Json.Nodes;
using FugaTES.Aplicacao.CasosDeUso.Recebimento;
using FugaTES.Aplicacao.Servicos.Recebimento;

namespace FugaTES.Testes;

/// <summary>
/// A REGRA DO PARCEIRO DE ENTREGA PARA PESSOA JURIDICA, pedida pelo operador em 10/11/2026.
///
/// O QUE ELA DIZ. Para PJ, quando o `to_Pesagem.IdParceiroEntrega` vem com um codigo DIFERENTE do
/// `to_Pesagem.IdParceiro` e esse codigo e VALIDO no SAP, os dois campos passam a ser o de entrega.
/// Quando o de entrega vem em branco ou zerado, os dois ficam com o IdParceiro - o que ja era o
/// comportamento antes desta regra, e continua igual.
///
/// DE ONDE VEM O PF/PJ. Do proprio SAP: o `BusinessPartnerCategory` ("1" pessoa fisica, "2"
/// pessoa juridica, conforme as constantes de EnviarClienteSapParaEmissorToledoCasoDeUso). A
/// consulta de fornecedor JA lia e JA exigia esse campo antes desta mudanca - ela so nao o
/// devolvia -, entao atender "o PF/PJ tem de ser buscado no SAP" nao custou nenhuma ida a rede
/// nova no caminho da pesagem.
///
/// O PF NAO ENTRA AQUI. O operador foi explicito de que ele tem regra propria, e ela vive na
/// evidencia do ticket do Guardian (BusinessPartnerPropriedade), noutra camada.
/// </summary>
public sealed class ParceiroEntregaPjTests
{
    private sealed class Sap(string category = "2", ToledoSupplierStatus status = ToledoSupplierStatus.Found)
        : IToledoSupplierLookup
    {
        public Task<ToledoSupplierResult> FindAsync(string code, CancellationToken ct)
            => Task.FromResult(new ToledoSupplierResult(status, code.PadLeft(10, '0'), code.PadLeft(10, '0'),
                "SAP SYNTHETIC SUPPLIER", "Z001", 200, new string('A', 64), category));
    }

    private static string Documento(string dono, string? entrega)
    {
        var root = JsonNode.Parse(ToledoSapOData201Tests.Payload)!;
        var item = root["to_Pesagem"]![0]!;
        item["IdParceiro"] = dono;
        item["ParceiroNome"] = "NOME DO DONO ORIGINAL";
        item["IdParceiroEntrega"] = entrega;
        item["ParceiroEntregaNome"] = "NOME NAO CONFIAVEL DO GUARDIAN";
        return root.ToJsonString();
    }

    private static (string Parceiro, string Nome, string Entrega) Aplicar(string dono, string? entrega, string categoria = "2")
    {
        var raw = Documento(dono, entrega);
        var proof = ToledoDeliveryPartners.ValidateAsync(raw, new Sap(categoria), default).GetAwaiter().GetResult();
        var item = JsonNode.Parse(ToledoDeliveryPartners.Apply(raw, proof))!["to_Pesagem"]![0]!;
        return (item["IdParceiro"]!.GetValue<string>(), item["ParceiroNome"]!.GetValue<string>(),
                item["IdParceiroEntrega"]!.GetValue<string>());
    }

    /// <summary>O CASO NOVO: PJ, entrega diferente e valida - os DOIS campos viram o de entrega.</summary>
    [Fact]
    public void Pj_com_entrega_diferente_e_valida_troca_os_dois()
    {
        var r = Aplicar("0020000051", "0020000162");

        Assert.Equal("0020000162", r.Parceiro);
        Assert.Equal("0020000162", r.Entrega);
        // O nome acompanha o codigo: codigo novo com nome antigo seria inconsistencia gravada.
        Assert.Equal("SAP SYNTHETIC SUPPLIER", r.Nome);
    }

    /// <summary>
    /// PF NAO MUDA NADA. A categoria "1" e pessoa fisica, e o operador disse que o PF tem regra
    /// propria - entao aqui o dono continua dono, mesmo com entrega diferente e valida.
    /// </summary>
    [Fact]
    public void Pf_com_entrega_diferente_nao_troca_o_dono()
    {
        var r = Aplicar("0020000051", "0020000162", categoria: "1");

        Assert.Equal("0020000051", r.Parceiro);
        Assert.Equal("NOME DO DONO ORIGINAL", r.Nome);
        Assert.Equal("0020000162", r.Entrega);
    }

    /// <summary>
    /// ENTREGA EM BRANCO OU ZERADA: o dono preenche os dois. Era assim antes da regra e continua -
    /// o operador pediu explicitamente que isso NAO mudasse.
    /// </summary>
    [Theory]
    [InlineData("")]
    [InlineData("0")]
    [InlineData("0000000000")]
    public void Entrega_vazia_ou_zerada_mantem_o_dono_nos_dois(string entrega)
    {
        var r = Aplicar("0020000051", entrega);

        Assert.Equal("0020000051", r.Parceiro);
        Assert.Equal("0020000051", r.Entrega);
        Assert.Equal("NOME DO DONO ORIGINAL", r.Nome);
    }

    /// <summary>ENTREGA IGUAL AO DONO nao e troca: nada muda, e o nome do dono fica.</summary>
    [Fact]
    public void Entrega_igual_ao_dono_nao_troca_nada()
    {
        var r = Aplicar("0020000051", "0020000051");

        Assert.Equal("0020000051", r.Parceiro);
        Assert.Equal("NOME DO DONO ORIGINAL", r.Nome);
    }

    /// <summary>
    /// ZEROS A ESQUERDA NAO SAO DIFERENCA. "20000051" e "0020000051" sao o mesmo parceiro, e tratar
    /// como diferentes faria uma troca que ninguem pediu - e, pior, uma troca invisivel na leitura.
    /// </summary>
    [Fact]
    public void Zeros_a_esquerda_nao_contam_como_codigo_diferente()
    {
        var r = Aplicar("0020000051", "20000051");

        Assert.Equal("0020000051", r.Parceiro);
        Assert.Equal("NOME DO DONO ORIGINAL", r.Nome);
    }

    /// <summary>
    /// ENTREGA DIFERENTE E INVALIDA NO SAP CONTINUA RECUSA - confirmado pelo operador. Nunca cai
    /// para o dono: cair seria enviar ao SAP um documento que o proprio SAP recusou validar.
    /// </summary>
    [Theory]
    [InlineData(ToledoSupplierStatus.NotFound, "TOLEDO_DELIVERY_BP_NOT_FOUND")]
    [InlineData(ToledoSupplierStatus.NotSupplier, "TOLEDO_DELIVERY_BP_NOT_SUPPLIER")]
    [InlineData(ToledoSupplierStatus.Blocked, "TOLEDO_DELIVERY_BP_BLOCKED")]
    public void Entrega_diferente_e_invalida_continua_recusa(ToledoSupplierStatus status, string codigo)
    {
        var raw = Documento("0020000051", "0020000162");

        var erro = Assert.Throws<ToledoDeliveryPartnerException>(() =>
            ToledoDeliveryPartners.ValidateAsync(raw, new Sap(status: status), default).GetAwaiter().GetResult());

        Assert.Equal(codigo, erro.Code);
    }

    /// <summary>
    /// A CATEGORIA ENTRA NA PROVA, e sem ela nao ha prova de PJ. Uma consulta que nao informa a
    /// categoria nao pode produzir prova V2 - e recusar aqui e melhor do que decidir sentido de
    /// lancamento por omissao.
    /// </summary>
    [Fact]
    public void Consulta_sem_categoria_nao_produz_prova()
    {
        var raw = Documento("0020000051", "0020000162");

        var erro = Assert.Throws<ToledoDeliveryPartnerException>(() =>
            ToledoDeliveryPartners.ValidateAsync(raw, new Sap(category: ""), default).GetAwaiter().GetResult());

        Assert.Equal("TOLEDO_DELIVERY_BP_INVALID_SAP_RESPONSE", erro.Code);
    }

    /// <summary>
    /// A PROVA DA VERSAO ANTERIOR CONTINUA SENDO APLICAVEL, com a semantica ANTIGA.
    ///
    /// A prova e persistida num evento de auditoria e lida de volta na hora de enviar ao SAP. No
    /// DEV110 e no QAS120 ha provas gravadas antes de 10/11/2026, sem categoria e sem dono
    /// original: recusa-las faria toda pesagem ja validada e ainda nao enviada parar com 422.
    ///
    /// Mas ela NAO pode produzir a regra nova - nao carrega a categoria que prova o PJ. Decidir a
    /// troca sobre ela seria afirmar pessoa juridica por omissao.
    /// </summary>
    [Fact]
    public void Prova_da_versao_anterior_aplica_a_semantica_antiga()
    {
        var raw = Documento("0020000051", "0020000162");
        var v2 = ToledoDeliveryPartners.ValidateAsync(raw, new Sap(), default).GetAwaiter().GetResult();
        var v1 = new ToledoDeliveryPartnerProof(ToledoDeliveryPartners.VersaoAnterior, v2.OriginalSha256, v2.CheckedAt,
            [.. v2.Items.Select(i => i with { OriginalOwner = null, Category = null })]);

        var item = JsonNode.Parse(ToledoDeliveryPartners.Apply(raw, v1))!["to_Pesagem"]![0]!;

        Assert.Equal("0020000051", item["IdParceiro"]!.GetValue<string>());
        Assert.Equal("0020000162", item["IdParceiroEntrega"]!.GetValue<string>());
        Assert.False(ToledoDeliveryPartners.EntregaVenceuNoIndice(v1, 1));
        Assert.True(ToledoDeliveryPartners.EntregaVenceuNoIndice(v2, 1));
    }

    /// <summary>
    /// A PROVA CONTINUA AMARRADA AO DOCUMENTO: dono original diferente do que esta no documento
    /// invalida a prova. Sem isso o campo novo seria uma porta para aplicar a prova de um documento
    /// noutro.
    /// </summary>
    [Fact]
    public void Prova_com_dono_original_de_outro_documento_e_recusada()
    {
        var raw = Documento("0020000051", "0020000162");
        var proof = ToledoDeliveryPartners.ValidateAsync(raw, new Sap(), default).GetAwaiter().GetResult();
        var adulterada = proof with { Items = [.. proof.Items.Select(i => i with { OriginalOwner = "0020000999" })] };

        var erro = Assert.Throws<ToledoDeliveryPartnerException>(() => ToledoDeliveryPartners.Apply(raw, adulterada));

        Assert.Equal("TOLEDO_DELIVERY_BP_PROOF_INVALID", erro.Code);
    }

    /// <summary>
    /// DOCUMENTO HISTORICO COM DONO ZERADO continua valido: sem dono com identidade a regra nao tem
    /// com o que comparar, entao ela nao se aplica - e isso nao e motivo para recusar o documento.
    /// Eu quase introduzi essa recusa, e o teste que nomeia esse historico foi quem me pegou.
    /// </summary>
    [Fact]
    public void Dono_zerado_com_entrega_valida_nao_e_recusa()
    {
        var r = Aplicar("0", "0020000162");

        Assert.Equal("0", r.Parceiro);
        Assert.Equal("0020000162", r.Entrega);
    }
}
