using FugaTES.Aplicacao.Servicos.Mvp;

namespace R158.SapInboundReadiness.Tests;

/// <summary>
/// O PORTAO QUE DECIDE SE "JA EXISTE NO GUARDIAN" E MOTIVO PARA PARAR.
///
/// O QUE ACONTECEU. Em 10/11/2026 tres contratos do QAS120 (11, 12 e 13) estavam presos em
/// R165AG_EXISTING_CONTRACT_RECONCILIATION_REQUIRED, retentando a cada cinco minutos
/// indefinidamente, porque o operador havia criado o contrato no Guardian a mao para destravar a
/// operacao. Era um circulo fechado: o contrato nao ia -> ele criava a mao -> criar a mao era o
/// que impedia o motor de concluir -> o proximo tambem nao ia.
///
/// O PIPELINE SEMPRE SOUBE ADOTAR. A adocao existe inteira em AcmR57Pipeline.Normal: consulta o
/// Guardian, exige que o contrato encontrado seja IDENTICO ao que iria criar, exige sequencial
/// valido e so entao registra o codigo confirmado. Nao foi preciso escrever adocao nenhuma - foi
/// preciso deixar de recusar antes de chegar la.
///
/// E A GUARDA NAO FOI APAGADA. Sao duas chaves e as duas tem de valer: o booleano de aprovacao e
/// uma referencia de evidencia provada. Autorizacao de uma palavra so e autorizacao que alguem
/// liga sem registrar quem foi - e estes testes fixam que meia autorizacao nao abre nada.
/// </summary>
public sealed class AdocaoContratoExistenteTests
{
    private static AcmR57NormalOptions Opcoes(bool aprovado = false, string? evidencia = null) => new()
    {
        Enabled = true,
        ExecutionAuthorized = true,
        AuthorizationReference = "R170-CONTINUO",
        AcmAutomatico = new() { Enabled = true, AuthorizationReference = "R170-CONTINUO", Centro = "3011" },
        ExistingContractAdoptionApproved = aprovado,
        ExistingContractAdoptionEvidence = evidencia
    };

    /// <summary>O padrao nao mudou: sem autorizacao, o recorte continuo exige contrato NOVO.</summary>
    [Fact]
    public void Sem_autorizacao_o_recorte_continuo_exige_contrato_novo()
        => Assert.True(new AcmR57NormalRuntimeGate(Opcoes()).ExigeContratoNovo);

    /// <summary>
    /// MEIA AUTORIZACAO NAO ABRE. O booleano sozinho poderia ser ligado por quem estivesse
    /// tentando destravar um contrato as 23h, sem deixar registro de quem autorizou.
    /// </summary>
    [Fact]
    public void So_o_booleano_nao_abre_o_portao()
        => Assert.True(new AcmR57NormalRuntimeGate(Opcoes(aprovado: true)).ExigeContratoNovo);

    /// <summary>E a evidencia sozinha tambem nao: ela registra, nao autoriza.</summary>
    [Fact]
    public void So_a_evidencia_nao_abre_o_portao()
        => Assert.True(new AcmR57NormalRuntimeGate(Opcoes(evidencia: "MICHAEL_10112026")).ExigeContratoNovo);

    /// <summary>
    /// EVIDENCIA EM BRANCO NAO CONTA COMO PROVADA, pela mesma regra que vale para
    /// AuthorizationReference e para a evidencia dos mapeamentos.
    /// </summary>
    [Theory]
    [InlineData("")]
    [InlineData("   ")]
    public void Evidencia_vazia_nao_conta(string evidencia)
        => Assert.True(new AcmR57NormalRuntimeGate(Opcoes(aprovado: true, evidencia: evidencia)).ExigeContratoNovo);

    /// <summary>Com as duas, o portao abre - e so entao o pipeline alcanca a adocao.</summary>
    [Fact]
    public void Com_as_duas_o_portao_abre()
        => Assert.False(new AcmR57NormalRuntimeGate(
            Opcoes(aprovado: true, evidencia: "MICHAEL_10112026")).ExigeContratoNovo);

    /// <summary>
    /// FORA DOS RECORTES O PORTAO NUNCA EXIGIU CONTRATO NOVO, e isto nao mudou: sem janela, sem
    /// recorte automatico e sem escopo manual, ExigeContratoNovo era e continua falso. O teste
    /// existe para a mudanca nao ter alterado o caminho que ja adotava.
    /// </summary>
    [Fact]
    public void Sem_recorte_nenhum_continua_falso()
        => Assert.False(new AcmR57NormalRuntimeGate(new AcmR57NormalOptions
        {
            Enabled = true,
            ExecutionAuthorized = true,
            AuthorizationReference = "R170-CONTINUO"
        }).ExigeContratoNovo);

    /// <summary>
    /// OS NOMES DAS DUAS CHAVES CASAM COM O DETECTOR DE ATESTADO do instalar-acm-qas.sh, que usa
    /// "*Approved" por TERMINAR e "*Evidence*" por CONTER. Nomea-las em portugues faria o
    /// instalador trata-las como configuracao comum e COPIAR a autorizacao do DEV para um
    /// ambiente novo, em silencio - exatamente o que aquele detector existe para impedir.
    /// </summary>
    [Fact]
    public void Os_nomes_sao_reconhecidos_como_atestado_pelo_instalador()
    {
        var booleano = nameof(AcmR57NormalOptions.ExistingContractAdoptionApproved);
        var evidencia = nameof(AcmR57NormalOptions.ExistingContractAdoptionEvidence);

        Assert.EndsWith("Approved", booleano, StringComparison.Ordinal);
        Assert.Contains("Evidence", evidencia, StringComparison.Ordinal);
    }
}
