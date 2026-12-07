using FugaTES.Aplicacao.Modelos.Sd;
using FugaTES.Aplicacao.Servicos.Sd;

namespace R158.SapInboundReadiness.Tests;

/// <summary>
/// O numero do protocolo e o pedido do cliente no texto ZNFE, pedidos pelo operador em
/// 02/12/2026 com o documento "TEXTOS NOTAS FISCAIS".
/// </summary>
/// <remarks>
/// <para>
/// O QUE ESTES TESTES PROTEGEM e a diferenca entre os dois campos novos e os seis da balanca:
/// estes NAO VAO AO FIM do texto quando nao acham o seu rotulo. O rotulo ausente nao e falta de
/// espaco - e o fluxo dizendo que aquela nota nao leva aquele campo. No documento da Fuga, a
/// exportacao indireta e o unico bloco sem linha de agendamento, e acido graxo e borra sao os
/// unicos sem pedido do cliente.
/// </para>
/// <para>
/// Acrescentar a linha ao fim nesses casos poria, numa nota fiscal, um campo que o modelo daquele
/// fluxo nao preve - e ninguem reportaria isso como defeito: a nota simplesmente sairia com uma
/// linha a mais.
/// </para>
/// </remarks>
public sealed class TextoNfeSdProtocoloTests
{
    /// <summary>Texto real da remessa 80003849: so "Agendamento:", sem o rotulo aninhado.</summary>
    private const string ComAgendamento =
        "VENDEDOR: BIOFUGA BANCO: ABC BANCO\n"
        + "PEDIDO(S):01.1112.25\n"
        + "Contrato Nro: 01.1112.25 Agendamento:\n"
        + "Placas:";

    /// <summary>Cadastro que ja traz o rotulo aninhado, como o documento da Fuga mostra a nota.</summary>
    private const string ComRotuloAninhado =
        "VENDEDOR: BIOFUGA BANCO: ITAU - MARAU\n"
        + "Agendamento: Numero do Protocolo:\n"
        + "PLACAS:";

    /// <summary>Exportacao indireta: nao ha linha de agendamento nenhuma.</summary>
    private const string SemAgendamento =
        "VENDEDOR: BIOFUGA\n"
        + "BANCO: CARTEIRA\n"
        + "PEDIDO(S) Cliente:\n"
        + "PLACAS:\n"
        + "MOTORISTA: CPF:";

    [Fact]
    public void Sem_o_rotulo_aninhado_o_protocolo_entra_no_espaco_do_agendamento()
    {
        var final = MapeadorTextoNfeSd.Compor(ComAgendamento, new(Protocolo: "198"));
        Assert.Contains("Agendamento: Numero do Protocolo: 198", final, StringComparison.Ordinal);
    }

    [Fact]
    public void Com_o_rotulo_aninhado_entra_so_o_numero()
    {
        var final = MapeadorTextoNfeSd.Compor(ComRotuloAninhado, new(Protocolo: "198"));
        Assert.Contains("Numero do Protocolo: 198", final, StringComparison.Ordinal);
        // E uma vez so: o rotulo nao e reescrito dentro do espaco que ja o tem.
        Assert.Equal(1, Vezes(final, "Numero do Protocolo:"));
    }

    [Fact]
    public void Sem_agendamento_o_protocolo_nao_entra_nem_vai_ao_fim()
    {
        var final = MapeadorTextoNfeSd.Compor(SemAgendamento, new(Protocolo: "198"));
        Assert.DoesNotContain("198", final, StringComparison.Ordinal);
        Assert.DoesNotContain("Protocolo", final, StringComparison.Ordinal);
    }

    [Fact]
    public void Agendamento_ja_preenchido_pela_ordem_nao_e_tocado()
    {
        const string jaTem = "Contrato Nro: 01.1112.25 Agendamento: combinado com o cliente\nPlacas:";
        var final = MapeadorTextoNfeSd.Compor(jaTem, new(Protocolo: "198"));
        Assert.Contains("Agendamento: combinado com o cliente", final, StringComparison.Ordinal);
        Assert.DoesNotContain("198", final, StringComparison.Ordinal);
    }

    [Fact]
    public void Pedido_do_cliente_entra_no_rotulo_proprio_e_nao_no_da_Fuga()
    {
        const string dosDois = "PEDIDO(S):01.1112.25 PEDIDO(S) Cliente:\nPlacas:";
        var final = MapeadorTextoNfeSd.Compor(dosDois, new(PedidoCliente: "TESTE MICHAEL"));
        Assert.Contains("PEDIDO(S) Cliente: TESTE MICHAEL", final, StringComparison.Ordinal);
        // O pedido da Fuga, que ja vinha preenchido, continua como estava.
        Assert.Contains("PEDIDO(S):01.1112.25", final, StringComparison.Ordinal);
    }

    [Fact]
    public void Sem_o_rotulo_do_pedido_do_cliente_o_valor_nao_vai_ao_fim()
    {
        var final = MapeadorTextoNfeSd.Compor(ComAgendamento, new(PedidoCliente: "TESTE MICHAEL"));
        Assert.DoesNotContain("TESTE MICHAEL", final, StringComparison.Ordinal);
    }

    /// <summary>
    /// Os seis campos da balanca continuam indo ao fim quando nao acham rotulo - a regra 3 nao
    /// mudou para eles. Este teste existe para a distincao nao se perder numa limpeza futura.
    /// </summary>
    [Fact]
    public void Os_campos_da_balanca_continuam_indo_ao_fim()
    {
        // Sem rotulo nosso na frente desde 03/12/2026, mas IR AO FIM e o que este teste guarda:
        // o campo da balanca nao pode seguir o pedido do cliente e simplesmente nao entrar.
        var final = MapeadorTextoNfeSd.Compor("VENDEDOR: BIOFUGA\n", new(Lacre: "77881"));
        Assert.EndsWith("\n77881", final, StringComparison.Ordinal);
    }

    /// <summary>
    /// Protocolo e pedido do cliente sozinhos JA SAO "algo a acrescentar": antes de 02/12/2026 uma
    /// pesagem sem lacre, placa, motorista nem CPF era recusada com SD_TEXTO_SEM_COMPLEMENTO, e
    /// agora ela pode ter protocolo a gravar.
    /// </summary>
    [Fact]
    public void Protocolo_sozinho_conta_como_complemento()
        => Assert.True(new ComplementoTextoNfeSd(Protocolo: "198").TemAlgo);

    // ----------------------------------------------------------------------------------------
    // O pedido do cliente sai da REFERENCIA que nos mesmos montamos e que volta na devolutiva.
    // O operador mostrou a tela do Guardian em 02/12/2026: "OV216-10-TESTE MICHAEL", e so a
    // ultima parte e o pedido.
    // ----------------------------------------------------------------------------------------

    [Theory]
    [InlineData("OV216-10-TESTE MICHAEL", "216", "10", "TESTE MICHAEL")]
    [InlineData("OV4274-10-49580", "4274", "10", "49580")]
    // O pedido do cliente e texto livre e pode ter hifen: quebrar a referencia em hifens perderia
    // metade dele. Por isso o prefixo e reconstruido, e nao procurado.
    [InlineData("OV216-10-NF-1234", "216", "10", "NF-1234")]
    // Referencia que para na linha nao tem pedido - ou a ordem nao trazia, ou ele nao coube nos
    // 33 caracteres do Guardian.
    [InlineData("OV216-10", "216", "10", null)]
    [InlineData("", "216", "10", null)]
    [InlineData(null, "216", "10", null)]
    public void Pedido_do_cliente_sai_da_referencia(string? referencia, string ordem, string linha, string? esperado)
        => Assert.Equal(esperado,
            MapeadorTextoNfeSd.PedidoDoClienteNaReferenciaTexto(referencia, ordem, linha));

    /// <summary>
    /// Sem ordem e linha em maos vale a forma generica: "OV", ate o segundo hifen, resto e pedido.
    /// </summary>
    [Fact]
    public void Sem_ordem_e_linha_vale_a_forma_da_referencia()
        => Assert.Equal("TESTE MICHAEL",
            MapeadorTextoNfeSd.PedidoDoClienteNaReferenciaTexto("OV216-10-TESTE MICHAEL", null, null));

    /// <summary>
    /// Referencia de OUTRA linha nao e aproveitada pelo prefixo - cai no plano B, que le o
    /// formato. O que ela NAO pode fazer e devolver pedaco do prefixo como se fosse pedido.
    /// </summary>
    [Fact]
    public void Referencia_fora_do_formato_nao_vira_pedido()
    {
        Assert.Null(MapeadorTextoNfeSd.PedidoDoClienteNaReferenciaTexto("216-10-TESTE", "216", "10"));
        Assert.Null(MapeadorTextoNfeSd.PedidoDoClienteNaReferenciaTexto("OV216", "216", "10"));
    }

    private static int Vezes(string texto, string trecho)
    {
        var n = 0;
        for (var i = texto.IndexOf(trecho, StringComparison.Ordinal); i >= 0;
             i = texto.IndexOf(trecho, i + trecho.Length, StringComparison.Ordinal)) n++;
        return n;
    }
}
