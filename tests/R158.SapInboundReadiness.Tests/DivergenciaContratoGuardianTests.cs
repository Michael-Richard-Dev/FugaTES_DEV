using FugaTES.Aplicacao.Modelos.Guardian;
using FugaTES.Aplicacao.Servicos.Mvp;

namespace R158.SapInboundReadiness.Tests;

/// <summary>
/// QUANDO O CONTRATO DO GUARDIAN DIFERE DO NOSSO, O SISTEMA PASSA A DIZER EM QUE CAMPO.
///
/// O QUE ESTA CLASSE COBRE, e por que ela existe. Em 10/11/2026 o contrato 13 do QAS120 passou a
/// recusar com R165U_EXISTING_CONTRACT_RECONCILIATION_REQUIRED - e esse rotulo era TUDO que o
/// sistema dizia, para NOVE campos comparados e para tres razoes diferentes (contrato ausente na
/// consulta, divergencia de campo, sequencial nao comprovado). Descobrir qual exigia consultar o
/// Guardian por fora, campo por campo; era mais rapido criar o protocolo a mao, e foi o que o
/// operador fez por varias noites.
///
/// A REGRA DE ACEITACAO NAO MUDOU. Identicos passou a delegar para Divergencias, entao as duas
/// nao podem mais discordar - e o que discordaria seria a MENSAGEM, que e justamente a que o
/// operador le.
/// </summary>
public sealed class DivergenciaContratoGuardianTests
{
    private static ContratoGuardianSet26 Base() => new("1013", "Contrato ACM 1013", 100m, "A", 5m, "E");

    [Fact]
    public void Contratos_iguais_nao_divergem_em_nada()
    {
        Assert.Empty(SincronizarContratoGuardian.Divergencias(Base(), Base()));
        Assert.True(SincronizarContratoGuardian.Identicos(Base(), Base()));
    }

    /// <summary>Cada campo comparado aparece pelo NOME quando difere - um por um.</summary>
    [Theory]
    [InlineData("Codigo")]
    [InlineData("Descricao")]
    [InlineData("ValorContrato")]
    [InlineData("Estado")]
    [InlineData("ValorProximidadeFimContrato")]
    [InlineData("TipoLancamento")]
    [InlineData("CodigoEmissor")]
    [InlineData("CodigoItem")]
    [InlineData("Veiculos")]
    public void O_campo_que_difere_e_nomeado(string campo)
    {
        var desejado = campo switch
        {
            "CodigoEmissor" => Base() with { CodigoEmissor = "20000161" },
            "CodigoItem" => Base() with { CodigoItem = "7000002" },
            "Veiculos" => Base() with { Veiculos = [new("V1", "AAA1A11")] },
            _ => Base()
        };
        var atual = campo switch
        {
            "Codigo" => Base() with { Codigo = "1014" },
            "Descricao" => Base() with { Descricao = "outra" },
            "ValorContrato" => Base() with { ValorContrato = 101m },
            "Estado" => Base() with { Estado = "B" },
            "ValorProximidadeFimContrato" => Base() with { ValorProximidadeFimContrato = 6m },
            "TipoLancamento" => Base() with { TipoLancamento = "S" },
            "CodigoEmissor" => desejado with { CodigoEmissor = "20000162" },
            "CodigoItem" => desejado with { CodigoItem = "7000001" },
            "Veiculos" => desejado with { Veiculos = [new("V2", "BBB2B22")] },
            _ => Base()
        };

        Assert.Equal([campo], SincronizarContratoGuardian.Divergencias(atual, desejado));
        Assert.False(SincronizarContratoGuardian.Identicos(atual, desejado));
    }

    /// <summary>
    /// OS TRES ULTIMOS CAMPOS SO CONTAM QUANDO NOS DECLARAMOS ALGO. "desejado nulo" significa "nao
    /// declaramos isto", e nao "tem de estar vazio no Guardian" - era assim no booleano antigo, e
    /// mudar aqui alteraria a regra de aceitacao em vez da mensagem.
    /// </summary>
    [Fact]
    public void O_que_nao_declaramos_nao_conta_como_divergencia()
    {
        var atual = Base() with { CodigoEmissor = "20000161", CodigoItem = "7000002", Veiculos = [new("V1", "AAA1A11")] };

        Assert.Empty(SincronizarContratoGuardian.Divergencias(atual, Base()));
    }

    /// <summary>
    /// VEICULOS AUSENTES NO GUARDIAN, declarados por nos, divergem - e o caso simetrico do
    /// anterior: ali nos nao declaramos; aqui declaramos e nao ha.
    /// </summary>
    [Fact]
    public void Veiculos_declarados_e_ausentes_divergem()
        => Assert.Equal(["Veiculos"], SincronizarContratoGuardian.Divergencias(
            Base(), Base() with { Veiculos = [new("V1", "AAA1A11")] }));

    /// <summary>A ordem dos veiculos nao importa: a comparacao ordena os dois lados.</summary>
    [Fact]
    public void Ordem_dos_veiculos_nao_e_divergencia()
    {
        var um = Base() with { Veiculos = [new("V1", "AAA1A11"), new("V2", "BBB2B22")] };
        var outro = Base() with { Veiculos = [new("V2", "BBB2B22"), new("V1", "AAA1A11")] };

        Assert.Empty(SincronizarContratoGuardian.Divergencias(um, outro));
    }

    /// <summary>
    /// VARIOS CAMPOS DIVERGENTES SAEM TODOS, na ordem da comparacao - e o texto resultante CABE no
    /// limite de 160 caracteres que o ResultadoFluxoMvp impoe. Ultrapassar faria o resultado ser
    /// recusado por campo inseguro, e o operador perderia a mensagem inteira por causa do tamanho.
    /// </summary>
    [Fact]
    public void Todos_os_campos_divergentes_caberiam_na_categoria()
    {
        var desejado = Base() with { CodigoEmissor = "A", CodigoItem = "B", Veiculos = [new("V1", "AAA1A11")] };
        var atual = new ContratoGuardianSet26("outro", "outra", 999m, "Z", 999m, "Z")
        {
            CodigoEmissor = "C", CodigoItem = "D", Veiculos = []
        };

        var campos = SincronizarContratoGuardian.Divergencias(atual, desejado);

        Assert.Equal(9, campos.Length);
        Assert.True(("CONTRATO_DIVERGE_EM_" + string.Join('_', campos)).Length <= 160);
    }
}
