using FugaTES.Aplicacao.Configuracao;
using FugaTES.HostIntegracao;

namespace R158.SapInboundReadiness.Tests;

/// <summary>
/// TODO AMBIENTE APROVADO TEM AS SUAS UNIDADES, E NENHUMA SE REPETE.
///
/// O QUE ESTA CLASSE IMPEDE, e que ja aconteceu. Em 09/11/2026 a lista de unidades aprovadas
/// existia em duas copias - uma no CarrierSystemdCredentials (receptores) e outra no
/// MotorSdCredenciais (motores SD) -, as duas escritas a mao com dois nomes. O QAS130 entrou em
/// AmbientesBanco, em AmbientesSap, em IngressosPrivadosReceptor, em RotasRetornoSd e em
/// LeituraPrivadaIngressos, e NAO entrou nessas duas: o motor do QAS130 recusou a partida com
/// SD_MOTOR_CREDENCIAL_DIRETORIO_INVALIDO lendo o diretorio CERTO, o dele.
///
/// O ancora e AmbientesBanco.Aprovados de proposito: e a lista que define o que e um ambiente do
/// FugaTES. Um ambiente novo reprova aqui no mesmo minuto em que e acrescentado la, em vez de
/// reprovar na VM depois de um pacote publicado.
/// </summary>
public sealed class UnidadesSystemdTests
{
    [Fact]
    public void Todo_ambiente_de_banco_tem_unidades_declaradas()
    {
        foreach (var ambiente in AmbientesBanco.Aprovados)
            Assert.NotNull(UnidadesSystemd.PorAmbiente(ambiente.Nome));
    }

    [Fact]
    public void Nenhuma_unidade_se_repete_entre_ambientes()
    {
        var todas = UnidadesSystemd.Aprovadas
            .SelectMany(u => new[] { u.Receptor, u.MotorSd, u.ComandoRetry })
            .ToArray();

        Assert.Equal(todas.Length, todas.Distinct(StringComparer.Ordinal).Count());
    }

    /// <summary>
    /// OS DOIS LEITORES LEEM A MESMA LISTA. Enquanto cada um tinha a sua copia, ampliar um e
    /// esquecer o outro nao reprovava em teste nenhum - era o estado real do repositorio hoje.
    /// </summary>
    [Fact]
    public void O_motor_sd_le_a_lista_unica()
    {
        Assert.Equal(UnidadesSystemd.MotoresSd, MotorSdCredenciais.ServicosAprovados);
        Assert.Equal(UnidadesSystemd.DiretoriosMotorSd, MotorSdCredenciais.DiretoriosAprovados);
    }

    [Theory]
    [InlineData("DEV110", "fugates-toledo-callback.service", "fugates-sd-protocolo.service", "fugates-acm-manual-retry.service")]
    // SEM numero: o QAS120 nasceu quando havia um ambiente de qualidade so. Renomear hoje pararia
    // servico no ar, e o nome da unidade e contrato com o systemd.
    [InlineData("QAS120", "fugates-callback-qas.service", "fugates-sd-protocolo-qas.service", "fugates-acm-manual-retry-qas.service")]
    [InlineData("QAS130", "fugates-callback-qas130.service", "fugates-sd-protocolo-qas130.service", "fugates-acm-manual-retry-qas130.service")]
    public void Os_nomes_sao_os_que_os_instaladores_escrevem(string ambiente, string receptor, string motor, string comando)
    {
        var u = UnidadesSystemd.PorAmbiente(ambiente)!;
        Assert.Equal(receptor, u.Receptor);
        Assert.Equal(motor, u.MotorSd);
        Assert.Equal(comando, u.ComandoRetry);
        Assert.Equal("/run/credentials/" + receptor, u.DiretorioReceptor);
        Assert.Equal("/run/credentials/" + motor, u.DiretorioMotorSd);
    }

    [Fact]
    public void Ambiente_fora_da_tabela_nao_tem_unidade()
        => Assert.Null(UnidadesSystemd.PorAmbiente("QAS999"));
}
