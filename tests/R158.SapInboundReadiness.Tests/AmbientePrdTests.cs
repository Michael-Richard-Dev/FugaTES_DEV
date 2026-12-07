using FugaTES.Aplicacao.Configuracao;
using FugaTES.HostIntegracao.Mm;

namespace R158.SapInboundReadiness.Tests;

/// <summary>
/// O ambiente de producao: tudo o que nao depende do SAP existe, e o que depende NAO existe.
/// </summary>
/// <remarks>
/// <para>
/// O CONTEXTO, 07/12/2026: o operador pediu para replicar o que ja esta construido num ambiente de
/// producao novo, espelhando o QAS130, e pediu explicitamente para deixar URL do SAP, URL do
/// Guardian e credenciais POR ULTIMO - "quando for disponibilizado pelo SAP nos so configuramos".
/// Estes testes sao a linha entre as duas metades.
/// </para>
/// <para>
/// A METADE QUE EXISTE: banco, sete papeis, porta do receptor, porta de leitura, porta de comando,
/// tres unidades systemd, rota de retorno, caminhos do MM e maquina. Nenhum deles precisa do SAP
/// para ser criado, instalado ou conferido, e todos tem invariante propria ancorada em
/// <see cref="AmbientesBanco.Aprovados"/> - ver UnidadesSystemdTests, ComandoRetryIngressosTests,
/// IngressosPrivadosReceptorTests e MaquinasAprovadasTests, que passaram a cobrar o PRD sozinhos.
/// </para>
/// <para>
/// A METADE QUE NAO EXISTE e a que mais vale ter teste: o par SAP. A tentacao, num ambiente a meio
/// caminho, e por um valor provisorio para "destravar" - e um par provisorio e um par APROVADO:
/// passaria o EhAprovado e o processo escreveria no endereco errado com toda a confianca. O teste
/// <see cref="O_PRD_ainda_nao_tem_par_SAP"/> cobra a ausencia, e o
/// <see cref="Nenhum_ambiente_aguardando_ja_tem_par"/> obriga a esvaziar a lista de espera na
/// mesma mudanca que criar o par - senao ela envelhece dizendo "falta configurar" sobre algo ja
/// configurado.
/// </para>
/// </remarks>
public sealed class AmbientePrdTests
{
    private static readonly AmbienteBanco Prd = AmbientesBanco.PorNome("PRD")!;

    // --- o que existe --------------------------------------------------------------------------

    [Fact]
    public void O_PRD_esta_na_lista_de_bancos_aprovados()
        => Assert.NotNull(Prd);

    /// <summary>
    /// BANCO E SETE PAPEIS PROPRIOS, nenhum emprestado de vizinho. Num ambiente que ainda nao tem
    /// par SAP, o par (banco, papel) e a UNICA defesa que existe: reusar um papel de QAS aqui
    /// faria um processo de producao mal configurado fechar o par do vizinho e subir.
    /// </summary>
    [Fact]
    public void O_PRD_tem_banco_e_papeis_proprios()
    {
        Assert.Equal("fugates_prd", Prd.Banco);
        Assert.Equal(7, Prd.Papeis.Length);
        Assert.All(Prd.Papeis, p => Assert.StartsWith("fugates_prd_", p, StringComparison.Ordinal));

        var dosOutros = AmbientesBanco.Aprovados
            .Where(a => a != Prd)
            .SelectMany(a => a.Papeis)
            .ToArray();
        Assert.All(Prd.Papeis, p => Assert.DoesNotContain(p, dosOutros));
    }

    /// <summary>O nome nao codifica o client, de proposito - decidido com o operador.</summary>
    [Fact]
    public void O_nome_do_ambiente_e_PRD_sem_numero_de_client()
        => Assert.Equal("PRD", Prd.Nome);

    /// <summary>
    /// A MAQUINA E OUTRA, e e o fato que forcou a tabela MaquinasAprovadas a existir. Enquanto os
    /// quatro ambientes dividiam uma VM, "maquina aprovada" e "maquina deste ambiente" eram a
    /// mesma pergunta.
    /// </summary>
    [Fact]
    public void O_PRD_roda_em_maquina_propria()
    {
        var maquina = MaquinasAprovadas.Exigir("PRD");

        Assert.Equal("vmfugatesprodfbc", maquina.Host);
        Assert.Equal("192.168.17.237", maquina.Ip);
        Assert.NotEqual(MaquinasAprovadas.HostHomologacao, maquina.Host);
        Assert.NotEqual(MaquinasAprovadas.IpHomologacao, maquina.Ip);
    }

    /// <summary>
    /// AS PORTAS SAO PROPRIAS, mesmo sendo outra maquina. As tabelas casam porta com ambiente, e
    /// numero repetido faria o par fechar para dois.
    /// </summary>
    [Fact]
    public void As_tres_portas_do_PRD_sao_proprias_e_nao_colidem()
    {
        Assert.Equal(18090, IngressosPrivadosReceptor.PorAmbiente(Prd)!.Porta);
        Assert.Equal(18770, LeituraPrivadaIngressos.PorAmbiente("PRD")!.PortaRemota);
        Assert.Equal(18771, ComandoRetryIngressos.PortaDe("PRD"));

        // nenhuma delas e de outro ambiente
        Assert.All(IngressosPrivadosReceptor.Aprovados.Where(i => i.Ambiente != Prd),
            i => Assert.NotEqual(18090, i.Porta));
        Assert.All(LeituraPrivadaIngressos.Aprovados.Where(i => i.Ambiente != "PRD"),
            i => Assert.NotEqual(18770, i.PortaRemota));
        Assert.All(ComandoRetryIngressos.Aprovados.Where(i => i.Ambiente != "PRD"),
            i => Assert.NotEqual(18771, i.Porta));
    }

    [Fact]
    public void As_tres_unidades_do_PRD_tem_sufixo_proprio()
    {
        var unidades = UnidadesSystemd.PorAmbiente("PRD")!;

        Assert.Equal("fugates-callback-prd.service", unidades.Receptor);
        Assert.Equal("fugates-sd-protocolo-prd.service", unidades.MotorSd);
        Assert.Equal("fugates-acm-manual-retry-prd.service", unidades.ComandoRetry);
    }

    /// <summary>
    /// A rota de retorno e um caminho NOSSO, do nginx da maquina de producao - por isso pode
    /// existir antes do par SAP. Falta o Guardian apontar para ela.
    /// </summary>
    [Fact]
    public void A_rota_de_retorno_do_PRD_existe_e_e_a_forma_longa()
    {
        var rota = RotasRetornoSd.PorAmbiente("PRD")!;

        Assert.Equal("/api/guardian/set26/callback/venda-prd", rota.Caminho);
        Assert.True(RotasRetornoSd.EhAprovada("http://192.168.17.237" + rota.Caminho, "PRD"));
        // e a do vizinho continua sendo recusada aqui
        Assert.Equal("SD_RETORNO_ROTA_DE_OUTRO_AMBIENTE",
            RotasRetornoSd.Motivo("http://192.168.17.237/venda-qas130", "PRD"));
    }

    [Fact]
    public void Os_caminhos_do_MM_do_PRD_sao_proprios()
    {
        Assert.Equal("/var/lib/fugates-mm-prd", MmRetryPolicyFile.ObservationDirectoryFor(Prd));
        Assert.Equal("/run/credentials/fugates-mm-prd-purchase-orders.service",
            MmRetryPolicyFile.RuntimeDirectoryFor(Prd));
        Assert.Equal("/etc/fugates/prd/mm-runtime.json", MmRetryPolicyFile.ConfigPathFor(Prd));
    }

    /// <summary>
    /// O campo 1006 do Guardian aceita o PRD. Ele sai da tabela de BANCO, nao da de SAP - por isso
    /// funciona antes do par, e e o que permite instalar e conferir o ambiente desde ja.
    /// </summary>
    [Fact]
    public void O_campo_de_ambiente_do_Guardian_aceita_o_PRD()
    {
        Assert.Equal("PRD", CampoAmbienteGuardian.Exigir("PRD"));
        Assert.Equal("PRD", CampoAmbienteGuardian.De(Prd).Valor);
    }

    // --- o que NAO existe, e tem de continuar nao existindo -------------------------------------

    /// <summary>
    /// O TESTE QUE GUARDA A DECISAO: sem par SAP, todo caminho que fale com o SAP recusa o PRD.
    /// Um par provisorio seria um par aprovado, e gravaria no endereco errado sem nada recusar.
    /// </summary>
    [Fact]
    public void O_PRD_ainda_nao_tem_par_SAP()
    {
        Assert.False(AmbientesSap.TemPar("PRD"));
        Assert.DoesNotContain("PRD", AmbientesSap.Aprovados.Select(a => a.Nome));
        Assert.Contains("PRD", AmbientesSap.AguardandoPar);
    }

    /// <summary>
    /// E A LISTA DE ESPERA NAO PODE ENVELHECER. Quando o par produtivo entrar, o nome tem de sair
    /// daqui na mesma mudanca; se ficar nos dois lugares, este teste falha. Sem ele a lista
    /// passaria a dizer "falta configurar" sobre um ambiente ja configurado - instrucao
    /// desatualizada se le como verdade.
    /// </summary>
    [Fact]
    public void Nenhum_ambiente_aguardando_ja_tem_par()
    {
        var nosDois = AmbientesSap.AguardandoPar.Where(AmbientesSap.TemPar).ToArray();

        Assert.True(nosDois.Length == 0,
            "Estes ambientes estao em AguardandoPar E em Aprovados — " + string.Join(", ", nosDois)
            + ". Ao criar o par SAP de um ambiente, tire o nome de AguardandoPar na mesma mudanca.");
    }

    /// <summary>
    /// E quem aguarda par TEM de ser um ambiente de banco de verdade. Um nome solto ali seria uma
    /// espera por algo que nao existe, e ninguem perceberia.
    /// </summary>
    [Fact]
    public void Quem_aguarda_par_e_ambiente_de_banco()
        => Assert.All(AmbientesSap.AguardandoPar, nome => Assert.NotNull(AmbientesBanco.PorNome(nome)));

    /// <summary>
    /// A maquina de producao NAO e maquina de ambiente de homologacao, e vice-versa. E a pergunta
    /// forte da MaquinasAprovadas exercitada com os dois ambientes reais - o primeiro par de
    /// maquinas de verdade que o sistema tem.
    /// </summary>
    [Theory]
    [InlineData("QAS130", "vmfugatesprodfbc")]
    [InlineData("QAS110", "vmfugatesprodfbc")]
    [InlineData("DEV110", "vmfugatesprodfbc")]
    [InlineData("PRD", "vm-fugatesbio")]
    public void Ambiente_na_maquina_do_outro_e_recusado(string ambiente, string host)
    {
        Assert.False(MaquinasAprovadas.EhMaquinaDe(ambiente, host));
        // e a pergunta fraca aceitaria - e por isso que ela nao serve onde o ambiente e conhecido
        Assert.True(MaquinasAprovadas.EhHostAprovado(host));
    }
}
