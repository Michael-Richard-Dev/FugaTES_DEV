using FugaTES.Aplicacao.Configuracao;

namespace R158.SapInboundReadiness.Tests;

/// <summary>
/// O PAR (AMBIENTE, PORTA) DO SERVICO DE COMANDOS DE REENVIO.
///
/// O QUE ESTA CLASSE IMPEDE. Ate 10/11/2026 a porta 18763 estava cravada em SETE lugares - o
/// Listen do host, o padrao do tunel, a guarda que recusava qualquer outra, as duas pontas do
/// "-L" do ssh, o connect de prova e o Uri do cliente. Havia um servico so, o do DEV110, e o
/// botao "Reenviar" do desktop do QAS120 apontava por construcao para ele: se passasse pelas
/// guardas de perfil, reprocessaria contra o BANCO DO DEV110.
///
/// Na pratica nao passava - o perfil do QAS120 foi removido em 09/11/2026 por apontar para o DEV
/// -, e o resultado era o botao nao fazer nada e nao dizer nada. O operador criava o protocolo a
/// mao no Postman por semanas.
/// </summary>
public sealed class ComandoRetryIngressosTests
{
    /// <summary>Cada ambiente tem a SUA porta, e a do DEV110 e a que ja esta no ar.</summary>
    [Theory]
    [InlineData("DEV110", 18763)]
    [InlineData("QAS120", 18766)]
    [InlineData("QAS130", 18767)]
    public void Cada_ambiente_tem_a_sua_porta(string ambiente, int porta)
        => Assert.Equal(porta, ComandoRetryIngressos.PortaDe(ambiente));

    /// <summary>
    /// NOME AUSENTE VALE DEV110, e isso preserva o servico que esta no ar: o unico perfil de
    /// comando existente foi escrito antes desta tabela e nao declara ambiente. Recusa-lo pararia
    /// producao na proxima publicacao para ganhar rigor.
    /// </summary>
    [Theory]
    [InlineData(null)]
    [InlineData("")]
    [InlineData("   ")]
    public void Perfil_sem_ambiente_continua_sendo_o_do_dev(string? ambiente)
        => Assert.Equal(18763, ComandoRetryIngressos.PortaDe(ambiente));

    /// <summary>Ambiente fora da tabela RECUSA pelo nome, em vez de cair num padrao.</summary>
    [Fact]
    public void Ambiente_desconhecido_recusa_em_vez_de_escolher_um()
        => Assert.Equal("ACM_COMMAND_ENVIRONMENT_REJECTED",
            Assert.Throws<InvalidOperationException>(() => ComandoRetryIngressos.PortaDe("QAS999")).Message);

    /// <summary>
    /// NENHUMA PORTA SE REPETE, nem entre os comandos nem contra as portas de LEITURA. Repetir
    /// seria dois servicos disputando a mesma porta - e foi assim que a 18763 teve de ser trocada
    /// pela 18764 no canal de leitura do QAS120, em 06/11/2026, depois de o inventario mostrar
    /// que ela ja era do fugates-acm-manual-retry.
    /// </summary>
    [Fact]
    public void Nenhuma_porta_colide_com_outra_nem_com_a_leitura()
    {
        var comandos = ComandoRetryIngressos.Aprovados.Select(i => i.Porta).ToArray();
        var leituras = LeituraPrivadaIngressos.Aprovados.Select(i => i.PortaRemota).ToArray();
        var todas = comandos.Concat(leituras).ToArray();

        Assert.Equal(todas.Length, todas.Distinct().Count());
    }

    /// <summary>
    /// TODO AMBIENTE DE BANCO TEM CANAL DE COMANDO DECLARADO. O ancora e AmbientesBanco.Aprovados
    /// pela mesma razao de UnidadesSystemdTests: ambiente novo reprova aqui no minuto em que entra
    /// na lista de ambientes, e nao na VM depois de um pacote publicado.
    /// </summary>
    [Fact]
    public void Todo_ambiente_tem_canal_de_comando()
    {
        foreach (var ambiente in AmbientesBanco.Aprovados)
        {
            var ingresso = ComandoRetryIngressos.Por(ambiente.Nome);
            Assert.NotNull(ingresso);
            Assert.Equal(ambiente, ingresso!.Banco);
        }
    }

    /// <summary>
    /// O PAR COM O BANCO TEM DE FECHAR. Um perfil dizendo "QAS120" com a configuracao de runtime
    /// do DEV110 abriria a porta do QAS e gravaria no banco do DEV: credencial legitima, nenhum
    /// erro, e o cruzamento mais caro que este sistema admite.
    /// </summary>
    [Fact]
    public void O_par_com_o_banco_fecha_so_quando_e_o_mesmo_ambiente()
    {
        Assert.True(ComandoRetryIngressos.ParConfere("QAS120", AmbientesBanco.Qas120));
        Assert.True(ComandoRetryIngressos.ParConfere("QAS130", AmbientesBanco.Qas130));
        Assert.False(ComandoRetryIngressos.ParConfere("QAS120", AmbientesBanco.Dev110));
        Assert.False(ComandoRetryIngressos.ParConfere("QAS130", AmbientesBanco.Qas120));
        Assert.False(ComandoRetryIngressos.ParConfere("QAS999", AmbientesBanco.Qas120));
        Assert.False(ComandoRetryIngressos.ParConfere("QAS120", null));
    }

    /// <summary>
    /// E O PERFIL SEM AMBIENTE SO FECHA COM O DEV110 - a compatibilidade nao virou uma brecha: um
    /// perfil omisso apontando para o banco do QAS continua recusado.
    /// </summary>
    [Fact]
    public void Perfil_sem_ambiente_nao_fecha_com_banco_de_qas()
    {
        Assert.True(ComandoRetryIngressos.ParConfere(null, AmbientesBanco.Dev110));
        Assert.False(ComandoRetryIngressos.ParConfere(null, AmbientesBanco.Qas120));
    }
}
