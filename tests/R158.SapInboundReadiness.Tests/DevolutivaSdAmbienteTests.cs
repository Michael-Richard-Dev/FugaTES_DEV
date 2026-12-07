using FugaTES.Aplicacao.Configuracao;
using FugaTES.Aplicacao.Modelos.Sd;
using FugaTES.Aplicacao.Servicos.Sd;

namespace R158.SapInboundReadiness.Tests;

/// <summary>
/// O CAMPO 1006 NA VOLTA: a devolutiva diz de qual ambiente a pesagem e, e o receptor recusa a que
/// pertence ao outro.
///
/// Quem preenche o 1006 somos NOS, na criacao do protocolo, a partir do par SAP do processo - nao
/// vem do SAP nem da balanca. Entao um valor diferente do ambiente deste receptor nao e divergencia
/// de dado externo: e uma pesagem do outro ambiente batendo aqui.
///
/// O ambiente esperado e o do BANCO em que o receptor escreve, derivado da cadeia de conexao. A
/// devolutiva tem de pertencer ao ambiente cujos dados vao ser alterados.
/// </summary>
public sealed class DevolutivaSdAmbienteTests
{
    private static string Corpo(string? ambiente) => $$"""
    {
      "SistemaBalanca": "Toledo",
      "DataPesagem": "10/31/2026 11:40:18 AM",
      "TipoPesagem": "S",
      "IdPesagem": "0020327",
      "Centro": "3011",
      "PesoBruto": "20000.0",
      "PesoTara": "10000.0",
      "PesoAntesDesconto": "10000.0",
      "PesoAposDesconto": "9870.5",
      "NomeMotorista": "MARCIO FERENZ",
      "Placa": "COF7595",
      "to_Pesagem": [{"Indice":1,"NrIndiceTotal":1,"IdParceiroEntrega":"20000453"}],
      "camposAdicionais":[
        {"numero":1003,"valor":"0000000782"},
        {"numero":1009,"valor":"000010"}
        {{(ambiente is null ? "" : $",{{\"numero\":1006,\"valor\":\"{ambiente}\"}}")}}
      ]
    }
    """;

    /// <summary>
    /// AUSENTE PASSA, e isto nao e tolerancia: o campo comecou a ser enviado em 07/11/2026, e
    /// pesagem de protocolo criado antes volta sem ele. Recusar o ausente derrubaria pesagem
    /// legitima no DEV110, que esta em producao.
    /// </summary>
    [Fact]
    public void Sem_o_campo_a_devolutiva_passa()
    {
        var d = LeitorDevolutivaSd.Ler(Corpo(null));

        Assert.Null(d.Ambiente);
        LeitorDevolutivaSd.ExigirAmbiente(d, AmbientesBanco.Dev110);
        LeitorDevolutivaSd.ExigirAmbiente(d, AmbientesBanco.Qas120);
    }

    /// <summary>O campo e lido pelo mesmo caminho da ordem e da linha: array, por numero.</summary>
    [Theory]
    [InlineData("DEV110")]
    [InlineData("QAS120")]
    public void O_campo_1006_e_lido_do_array_de_campos_adicionais(string nome)
        => Assert.Equal(nome, LeitorDevolutivaSd.Ler(Corpo(nome)).Ambiente);

    /// <summary>Casando, passa - e e o caminho normal dos dois ambientes.</summary>
    [Theory]
    [InlineData("DEV110")]
    [InlineData("QAS120")]
    public void Ambiente_que_casa_passa(string nome)
    {
        var d = LeitorDevolutivaSd.Ler(Corpo(nome));

        LeitorDevolutivaSd.ExigirAmbiente(d, AmbientesBanco.PorNome(nome)!);
    }

    /// <summary>
    /// O CRUZAMENTO E RECUSADO, nas duas direcoes. Sem esta recusa o campo seria so um rotulo: a
    /// pesagem do QAS120 entraria no banco do DEV com credencial valida e sem erro nenhum.
    /// </summary>
    [Theory]
    [InlineData("QAS120", "DEV110")]
    [InlineData("DEV110", "QAS120")]
    // CAIXA DIFERENTE AINDA E O MESMO AMBIENTE, e cai aqui em vez de em "desconhecido":
    // AmbientesBanco.PorNome compara ignorando caixa, de proposito - e o mesmo metodo que le nome
    // de ambiente de configuracao. Nos nunca emitimos assim (CampoAmbienteGuardian.Exigir devolve
    // o nome canonico), mas reconhecer a variante e melhor que recusa-la: a recusa continua
    // acontecendo pelo motivo certo, o cruzamento.
    [InlineData("qas120", "DEV110")]
    public void Ambiente_cruzado_e_recusado(string declarado, string receptor)
    {
        var d = LeitorDevolutivaSd.Ler(Corpo(declarado));

        var erro = Assert.Throws<DevolutivaSdInvalidaException>(
            () => LeitorDevolutivaSd.ExigirAmbiente(d, AmbientesBanco.PorNome(receptor)!));

        Assert.Equal("SD_DEVOLUTIVA_AMBIENTE_CRUZADO", erro.Codigo);
        // O motivo nomeia os dois lados: quem recebe a recusa precisa saber qual e qual.
        Assert.Contains(AmbientesBanco.PorNome(declarado)!.Nome, erro.Detalhe, StringComparison.Ordinal);
        Assert.Contains(receptor, erro.Detalhe, StringComparison.Ordinal);
    }

    /// <summary>
    /// NOME DESCONHECIDO E RECUSA, E NAO "AUSENTE". Tratar texto que nao e ambiente como ausente
    /// aceitaria qualquer coisa no campo - inclusive "DEV", que parece certo e nao e nenhum dos
    /// dois nomes aprovados.
    /// </summary>
    [Theory]
    [InlineData("DEV")]
    // "PRD" saiu daqui em 07/12/2026: virou ambiente aprovado, com banco e papeis proprios.
    [InlineData("QAS140")]
    [InlineData("0")]
    public void Nome_fora_dos_aprovados_e_recusado(string nome)
    {
        var d = LeitorDevolutivaSd.Ler(Corpo(nome));

        Assert.Equal("SD_DEVOLUTIVA_AMBIENTE_DESCONHECIDO",
            Assert.Throws<DevolutivaSdInvalidaException>(
                () => LeitorDevolutivaSd.ExigirAmbiente(d, AmbientesBanco.Dev110)).Codigo);
    }
}
