namespace FugaTES.WinForms;

public partial class FrmIntegracoes : Form
{
    public FrmIntegracoes(Transportadoras.CarrierDesktopLifecycle? lifecycle=null,Transportadoras.SafeDemoReadOnlySessionR50? demo=null,Func<FrmMonitorMvp>? monitorAcm=null,
        Func<FrmContratosAcm>? contractsRead=null,Func<Transportadoras.MasterdataR3.FrmTransportadoraMasterdata>? carriersRead=null,
        Func<Guardian.FrmProtocolosPreCadastro>? protocolsRead=null,Func<Toledo.FrmRecebimentosToledo>? toledoRead=null,Func<FrmPedidosCompraMm>? mmRead=null)
    {
        InitializeComponent();
        var r57=File.Exists(Path.Combine(AppContext.BaseDirectory,"Acm.execution.R57.json"));
        var r55=File.Exists(Path.Combine(AppContext.BaseDirectory,"Acm.preview.R55.json"));
        if(demo is not null)Text=r57?"Integrações — DEMO R57 — offline":r55?"Integrações — DEMO R55 — offline":File.Exists(Path.Combine(AppContext.BaseDirectory,"Acm.preview.R53.json"))?"Integrações — DEMO R53 — somente leitura":"Integrações — DEMO R50 — somente leitura";
        // A construcao do menu vive em FrmCadastros.CriarMenu: o painel inicial tambem o abre, e
        // duplicar a regra aqui faria as duas portas divergirem (ver o comentario la).
        cadastros.Click += (_,_) =>
        {
            using var menu=FrmCadastros.CriarMenu(lifecycle,demo,carriersRead,somenteLeitura:monitorAcm is not null);
            menu.ShowDialog(this);
        };
        guardian.Click += (_,_) => {using var tela=new Transportadoras.MasterdataR3.FrmCadastrosGuardianR3(lifecycle?.Masterdata,lifecycle,demo);tela.ShowDialog(this);};
        // No modo demo o SAP e consulta manual por BP; abrir a varredura SD daria a impressao de
        // uma busca que essa sessao nao faz.
        // Abertura assincrona: a conexao com o 5433 sobe um tunel SSH, e esperar por ele na
        // thread da interface trava a janela.
        devolutivasSd.Enabled = demo is null;
        devolutivasSd.Click += async (_, _) =>
        {
            devolutivasSd.Enabled = false;
            try { using var tela = await Sd.DevolutivasSdComposition.CriarAsync(CancellationToken.None); tela.ShowDialog(this); }
            finally { if (!IsDisposed) devolutivasSd.Enabled = demo is null; }
        };
        ordensVendaSd.Enabled = demo is null;
        ordensVendaSd.Click += (_, _) => { using var tela = Sd.OrdensVendaSdComposition.Criar(); tela.ShowDialog(this); };
        transportadoras.Click += (_, _) =>
        {
            using var tela=CriarTelaTransportadoras(demo is null?Runtime.AmbienteDesktop.Nome:"",demo is not null,
                ()=>Cadastros.CadastrosSapComposition.Criar(FugaTES.Aplicacao.Consultas.CadastrosSap.CategoriaCadastroSap.Transportadoras),
                ()=>demo is not null?new Transportadoras.MasterdataR3.FrmCadastrosGuardianR3(demo:demo)
                    :carriersRead?.Invoke()??new Transportadoras.MasterdataR3.FrmTransportadoraMasterdata(readOnly:monitorAcm is not null));
            tela.ShowDialog(this);
        };
    }
    internal static Form CriarTelaTransportadoras(string ambiente,bool modoDemo,Func<Form> catalogFactory,Func<Form> legacyFactory)
        =>!modoDemo&&ambiente==FugaTES.Aplicacao.Configuracao.AmbientesSap.Qas130.Nome?catalogFactory():legacyFactory();
    /// <summary>
    /// Tela de contratos fora do modo unificado, com as variantes de demonstracao.
    /// <para>
    /// Veio do clique do botao "Contratos ACM", removido desta tela em 17/11/2026 — a entrada passou
    /// a ser Modulo > ACM > Contrato, no painel. Ficou AQUI porque depende de DemoAcmDisconnected,
    /// que e privada desta classe. Vir junto foi proposital: recriar so o caminho feliz la teria
    /// perdido as variantes R57, R55, R53 e a mensagem de bloqueio operacional.
    /// </para>
    /// </summary>
    internal static Form CriarTelaContratosLocal(Transportadoras.SafeDemoReadOnlySessionR50? demo)
    {
        if(demo is null)return Acm.ContratosAcmComposition.Criar();

        var r57=File.Exists(Path.Combine(AppContext.BaseDirectory,"Acm.execution.R57.json"));
        var r55=File.Exists(Path.Combine(AppContext.BaseDirectory,"Acm.preview.R55.json"));
        var r53=File.Exists(Path.Combine(AppContext.BaseDirectory,"Acm.preview.R53.json"));

        if(r57)return new FrmContratosAcm(new FugaTES.Aplicacao.Consultas.ContratosAcm.ContratosAcmConsulta(new DemoAcmDisconnected()),execucaoR57:true);
        if(r55||r53)return new FrmContratosAcm(new FugaTES.Aplicacao.Consultas.ContratosAcm.ContratosAcmConsulta(new DemoAcmDisconnected()),restPreview:true);
        return new FrmContratosAcm(new FugaTES.Aplicacao.Consultas.ContratosAcm.ContratosAcmConsulta(new DemoAcmDisconnected()),operationalBlocker:"ACM: BLOQUEADO — PostgreSQL DEV não conectado/atestado.\r\nCentro 3011; contrato 0000001031/V2: nenhuma consulta realizada.\r\nSOAP ConsultaContrato isolada não executada; igualdade Guardian não comprovada.\r\nCadastraContrato, AlteraContrato e SAP POST desabilitados; nenhum processamento automático.");
    }

    private sealed class DemoAcmDisconnected:FugaTES.Aplicacao.Consultas.ContratosAcm.IContratosAcmReadRepository
    {
        public Task<IReadOnlyList<FugaTES.Aplicacao.Consultas.ContratosAcm.ContratoAcmLeitura>> ConsultarAsync(string centro,CancellationToken ct)=>throw new InvalidOperationException("R50_DATABASE_NOT_ACTIVATED");
    }
}
