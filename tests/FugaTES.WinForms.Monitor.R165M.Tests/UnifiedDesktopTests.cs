using FugaTES.Aplicacao.Consultas.Monitor;
using FugaTES.Persistencia.Consultas.Monitor;
using FugaTES.WinForms;
using FugaTES.WinForms.Monitor;

namespace FugaTES.Testes;

public sealed class UnifiedDesktopTests
{
    [Fact]
    public void Unified_main_session_is_part_of_the_same_desktop_assembly()
        => Assert.NotNull(typeof(PainelInicialForm).Assembly.GetType("FugaTES.WinForms.Monitor.UnifiedDesktopSession"));

    [Fact]
    public void Persisted_protocol_is_available_without_inventing_callback_or_real_Guardian_result()
    {
        var row=new MonitorIntegracao{Fluxo="R165AL GUARDIAN SIMULADO",EstadoMotor="CONCLUIDA",ProtocoloGuardian="986801"};
        var data=new MonitorAcmDados{ContratosDisponiveis=true,Protocolo="986801",Contrato="0000986801",CodigoGuardian="0000986801"};
        var steps=MonitorFluxoAcm.Criar(row,new([],[],[]),data);
        var protocol=steps.Single(x=>x.Etapa=="Protocolo Guardian");
        Assert.Equal("CONCLUIDO",protocol.Estado);Assert.Contains("SIMULADO",protocol.Evidencia);Assert.Contains("986801",protocol.Evidencia);
        Assert.Equal("INDISPONIVEL",steps.Single(x=>x.Etapa=="Callback pesagem").Estado);
    }
    [Fact]
    public void Main_shell_opens_without_starting_the_carrier_or_a_corporate_provider()
    {
        GuardianProtocolFormTests.OnSta(()=>
        {
            var starts=0;
            var lifecycle=new FugaTES.WinForms.Transportadoras.CarrierDesktopLifecycle(_=>
            {Interlocked.Increment(ref starts);throw new InvalidOperationException("NO_CORPORATE_START");},TimeProvider.System);
            using var form=new PainelInicialForm(carrier:lifecycle,unified:new(new(),Path.GetTempPath()));
            form.ShowInTaskbar=false;form.StartPosition=System.Windows.Forms.FormStartPosition.Manual;form.Location=new(-20000,-20000);
            form.Show();System.Windows.Forms.Application.DoEvents();
            // O titulo diz o ambiente DESTE desktop, nao "DEV110" escrito. Sob o runner nao ha
            // FugaTES.carrier.json ao lado do binario, e por isso o ambiente e o desconhecido -
            // que e a resposta certa: um titulo que afirmasse DEV110 sem ler perfil nenhum
            // mentiria num desktop de QAS120.
            Assert.Equal(0,starts);
            Assert.StartsWith("FugaTES — ",form.Text,StringComparison.Ordinal);
            Assert.Contains(FugaTES.WinForms.Runtime.AmbienteDesktop.Nome,form.Text,StringComparison.Ordinal);
            Assert.Contains("UNIFICADO",form.Text);
            var modules=GuardianProtocolFormTests.Descendants(form).OfType<System.Windows.Forms.DataGridView>().Single(x=>x.Name=="UnifiedModules");
            Assert.Equal(6,modules.Rows.Count);form.Close();
        });
    }
    [Fact]
    public void Unified_carrier_view_cannot_open_a_provider_or_enable_business_actions()
    {
        GuardianProtocolFormTests.OnSta(()=>
        {
            using var form=new FugaTES.WinForms.Transportadoras.MasterdataR3.FrmTransportadoraMasterdata(readOnly:true);
            var buttons=GuardianProtocolFormTests.Descendants(form).OfType<System.Windows.Forms.Button>().ToArray();
            Assert.NotEmpty(buttons);Assert.All(buttons,b=>Assert.False(b.Enabled));
        });
    }
    [Fact]
    public void Returning_home_preserves_unified_physical_environment()
    {
        GuardianProtocolFormTests.OnSta(()=>
        {
            using var form=new PainelInicialForm(unified:new(new(),Path.GetTempPath()));
            typeof(PainelInicialForm).GetMethod("BtnInicio_Click",System.Reflection.BindingFlags.Instance|System.Reflection.BindingFlags.NonPublic)!.Invoke(form,[form,EventArgs.Empty]);
            var texts=GuardianProtocolFormTests.Descendants(form).Select(c=>c.Text).ToArray();
            Assert.Contains(texts,t=>t.Contains("PostgreSQL físico"));
            Assert.DoesNotContain(texts,t=>t.Contains("DESKTOP_NOT_INITIALIZED"));
        });
    }
    /// <summary>
    /// O INICIO NAO MOSTRA NEM O RESUMO NEM A GRADE DE MODULOS.
    /// </summary>
    /// <remarks>
    /// <para>
    /// Ate 01/12/2026 este teste cobrava que um nao COBRISSE o outro - "summary.Bottom &lt;
    /// grid.Top" -, porque os dois apareciam na tela ao mesmo tempo. Desde que o Inicio virou o
    /// logotipo ao centro, no padrao do FugaPET, os dois saem de cena: a grade era texto fixo,
    /// seis linhas escritas no codigo, e o resumo passou para Configuracoes.
    /// </para>
    /// <para>
    /// A comparacao de posicao parou de provar o que prometia e passou a REPROVAR UMA TELA
    /// CORRETA: controle invisivel nao e posicionado pelo layout, entao a grade escondida fica
    /// com o Top do momento em que foi criada, e o resumo escondido cai depois dela. O que vale
    /// conferir agora e o fato novo - que nenhum dos dois esta a vista -, e e isso que ficou.
    /// </para>
    /// </remarks>
    [Fact]
    public void Unified_home_shows_neither_summary_nor_module_table()
    {
        GuardianProtocolFormTests.OnSta(()=>
        {
            using var form=new PainelInicialForm(unified:new(new(),Path.GetTempPath()));
            form.ShowInTaskbar=false;form.StartPosition=System.Windows.Forms.FormStartPosition.Manual;form.Location=new(-20000,-20000);
            form.Show();System.Windows.Forms.Application.DoEvents();
            var controls=GuardianProtocolFormTests.Descendants(form).ToArray();
            Assert.False(controls.Single(c=>c.Name=="LblResumoConteudo").Visible);
            Assert.False(controls.Single(c=>c.Name=="UnifiedModules").Visible);
            form.Close();
        });
    }
    [Fact]
    public void Ambiguous_correlation_blocks_protocol_despite_an_id()
    {
        var steps=MonitorFluxoAcm.Criar(new(){Fluxo="R165AL GUARDIAN SIMULADO"},new([],[],[]),new(){Protocolo="986801",CorrelacaoAmbigua=true});
        Assert.Equal("BLOQUEADO",steps.Single(x=>x.Etapa=="Protocolo Guardian").Estado);
    }
}
