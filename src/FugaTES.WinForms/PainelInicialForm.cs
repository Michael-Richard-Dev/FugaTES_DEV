namespace FugaTES.WinForms;

public partial class PainelInicialForm : Form
{
    private readonly Color corMenuAtivo = Color.FromArgb(34, 102, 141);
    private readonly Color corMenuPadrao = Color.FromArgb(38, 43, 51);

    private readonly Transportadoras.CarrierDesktopLifecycle? carrier;
    private readonly Transportadoras.SafeDemoReadOnlySessionR50? demo;
    private bool carrierStopping,carrierStopped;
    private readonly Monitor.UnifiedDesktopSession? unified;
    private readonly string? perfil;
    private readonly System.Windows.Forms.Timer connectionTimer=new(){Interval=10000};
    private readonly Label connectionStatus=new(){Name="PhysicalConnectionStatus",AutoSize=false,Height=100,
        Anchor=AnchorStyles.Left|AnchorStyles.Top|AnchorStyles.Right,ForeColor=Color.DarkRed};
    /// <param name="perfil">
    /// O perfil de quem entrou, de <see cref="FugaTES.Aplicacao.Consultas.Seguranca.PerfisAcesso"/>.
    /// Nulo ou desconhecido deixa o menu no minimo - ver <see cref="AplicarPerfil"/>.
    /// </param>
    public PainelInicialForm(Transportadoras.CarrierDesktopLifecycle? carrier=null,Transportadoras.SafeDemoReadOnlySessionR50? demo=null,Monitor.UnifiedDesktopSession? unified=null,string? perfil=null)
    {
        this.carrier=carrier;this.demo=demo;this.unified=unified;this.perfil=perfil;
        InitializeComponent();
        AplicarPerfil();
        Text=Runtime.AmbienteDesktop.Titulo("v"+typeof(PainelInicialForm).Assembly.GetName().Version?.ToString(3));
        SelecionarBotaoMenu(BtnInicio);
        if(unified is not null)
        {
            ConfigureUnifiedHome();
            unified.ConnectionChanged+=ShowPhysicalConnection;
            connectionTimer.Tick+=async(_,_)=>await unified.RefreshConnectionAsync();
            FormClosed+=(_,_)=>{connectionTimer.Stop();connectionTimer.Dispose();unified.ConnectionChanged-=ShowPhysicalConnection;};
            return;
        }
        LblAmbiente.Text = "Ambiente: " + Runtime.DesktopRuntime.EnvironmentDisplay;
        LblSubtituloSistema.Text = "Ambiente " + Runtime.DesktopRuntime.EnvironmentDisplay + " — consultas operacionais";
        LblBanco.Text = Runtime.DesktopRuntime.Connected ? "Banco: Conectado" : "Banco: Não conectado";
        LblResumoConteudo.Text = Runtime.DesktopRuntime.Connected
            ? "PostgreSQL validado. Desktop em modo somente leitura."
            : Runtime.DesktopRuntime.FailureText;
        if(unified is not null)ConfigureUnifiedHome();
        if(demo is not null){
            Text=File.Exists(Path.Combine(AppContext.BaseDirectory,"Acm.execution.R57.json"))?"FugaTES — DEMO R57 — OFFLINE":File.Exists(Path.Combine(AppContext.BaseDirectory,"Acm.preview.R55.json"))?"FugaTES — DEMO R55 — OFFLINE":File.Exists(Path.Combine(AppContext.BaseDirectory,"Acm.preview.R53.json"))?"FugaTES — DEMO R53 — SOMENTE LEITURA":demo.GuardianRead is null?"FugaTES — DEMO R50 — SOMENTE LEITURA":"FugaTES — DEMO R50B — SOMENTE LEITURA";
            LblResumoConteudo.AutoSize=false;
            LblResumoConteudo.Size=new Size(Math.Max(300,PnlConteudo.ClientSize.Width-56),180);
            LblResumoConteudo.Anchor=AnchorStyles.Top|AnchorStyles.Left|AnchorStyles.Right;
            MostrarDemo();
        }
    }

    protected override async void OnShown(EventArgs e)
    {
        base.OnShown(e);
        if(unified is not null){connectionTimer.Start();await unified.RefreshConnectionAsync();return;}
        if(demo is not null)return;
        carrier?.Start();
        // A abertura automatica do Monitor ACM na partida saiu junto com o botao Monitoramento,
        // removido em 17/11/2026. Mantê-la abriria uma tela que o menu nao oferece mais.
    }

    protected override async void OnFormClosing(FormClosingEventArgs e)
    {
        if(demo is not null&&!carrierStopped){e.Cancel=true;base.OnFormClosing(e);if(carrierStopping)return;carrierStopping=true;await demo.StopAsync();carrierStopped=true;Close();return;}
        if(carrier is null||carrierStopped){base.OnFormClosing(e);return;}
        e.Cancel=true;base.OnFormClosing(e);
        if(carrierStopping)return;
        carrierStopping=true;LblResumoConteudo.Text="Encerrando sincronização de transportadoras com segurança...";
        await carrier.StopAsync();
        carrierStopped=true;Close();
    }

    private void BtnInicio_Click(object? sender, EventArgs e)
    {
        SelecionarBotaoMenu(BtnInicio);
        if(unified is not null){LblTituloConteudo.Text="Início";ConfigureUnifiedHome();return;}
        LblAmbiente.Text = "Ambiente: " + Runtime.DesktopRuntime.EnvironmentDisplay;
        LblSubtituloSistema.Text = "Ambiente " + Runtime.DesktopRuntime.EnvironmentDisplay + " — consultas operacionais";
        LblBanco.Text = Runtime.DesktopRuntime.Connected ? "Banco: Conectado" : "Banco: Não conectado";
        LblResumoConteudo.Text = Runtime.DesktopRuntime.Connected
            ? "PostgreSQL validado. Desktop em modo somente leitura."
            : Runtime.DesktopRuntime.FailureText;
        LblTituloConteudo.Text = "Início";
        if(demo is not null){MostrarDemo();return;}
        LblResumoConteudo.Text = Runtime.DesktopRuntime.Connected ? "PostgreSQL validado. Desktop em modo somente leitura." : Runtime.DesktopRuntime.FailureText;
    }

    private void BtnConfiguracoes_Click(object? sender, EventArgs e)
    {
        SelecionarBotaoMenu(BtnConfiguracoes);
        LblTituloConteudo.Text = "Configurações";
        if(unified is not null){LblResumoConteudo.Text=unified.Summary+"\r\nPerfis e credenciais anteriores preservados; nenhum worker ou envio habilitado.";return;}
        if(demo is not null){MostrarDemo();return;}
        LblResumoConteudo.Text = Runtime.DesktopRuntime.Connected ? "Configuração HML validada; segredos protegidos pelo Windows." : Runtime.DesktopRuntime.FailureText;
    }

    // Entrada direta para o menu de cadastros, que ate 17/11/2026 so era alcancavel por dentro de
    // Integracoes. A construcao do menu NAO e repetida aqui: vem de FrmCadastros.CriarMenu, para as
    // duas portas nao divergirem em modo demo ou somente-leitura.
    private void BtnCadastro_Click(object? sender, EventArgs e)
    {
        SelecionarBotaoMenu(BtnCadastro);
        LblTituloConteudo.Text = "Cadastro";
        LblResumoConteudo.Text = "Emissores, materiais, motoristas, transportadoras e veículos.";

        using var menu = FrmCadastros.CriarMenu(
            carrier,
            demo,
            unified is null ? null : new Func<Transportadoras.MasterdataR3.FrmTransportadoraMasterdata>(unified.CreateCarriers),
            somenteLeitura: unified is not null);
        menu.ShowDialog(this);
    }

    // Abre o menu de modulos (ACM, MM e SD), no mesmo molde do menu de Cadastros. O destino de cada
    // modulo ainda nao foi definido: FrmModulos recebe um delegate de abertura e, enquanto ele for
    // nulo, cada botao diz que o destino esta por definir em vez de nao reagir ao clique.
    private void BtnModulo_Click(object? sender, EventArgs e)
    {
        SelecionarBotaoMenu(BtnModulo);
        LblTituloConteudo.Text = "Módulo";
        LblResumoConteudo.Text = "ACM, MM e SD.";

        // sdDisponivel espelha o que Integracoes fazia: os botoes de SD ficavam desabilitados em
        // sessao de demonstracao.
        using var menu = new FrmModulos(AbrirModulo, AbrirEntradaAcm, sdDisponivel: demo is null,
            areas: FugaTES.Aplicacao.Consultas.Seguranca.PerfisAcesso.Areas(perfil));
        menu.ShowDialog(this);
    }

    // Abre o menu de seguranca (Usuarios, Perfis e permissoes, Sessoes ativas). Linha por linha
    // igual ao BtnModulo_Click acima, e de proposito: os dois sao menus abertos do painel, e um
    // deles marcar o botao lateral enquanto o outro nao marcasse apareceria como defeito.
    //
    // Usuarios ja tem destino; Perfis e Sessoes ainda nao, e FrmSeguranca ANUNCIA isso no clique
    // em vez de ficar muda. E por isso que o delegate devolve Form? e nao Form: o nulo E a
    // resposta "esta area ainda nao existe", e nao um esquecimento.
    /// <summary>
    /// Esconde do menu lateral as areas que o perfil nao alcanca.
    /// </summary>
    /// <remarks>
    /// <para>
    /// ESCONDE, e nao desabilita. Botao cinza anuncia que existe algo ali e convida a pedir acesso
    /// a quem talvez nao devesse nem saber que a area existe. Esconder diz menos, que e o certo
    /// para quem nao tem o direito de ver.
    /// </para>
    /// <para>
    /// O Inicio NUNCA some: ele e a tela de estado, e um painel sem nenhuma entrada abriria vazio
    /// e pareceria defeito. Perfil desconhecido - nulo, vazio ou fora da lista - fica so com ele.
    /// </para>
    /// <para>
    /// ISTO NAO E A UNICA TRANCA, e nao deveria ser: esconder botao e conforto de interface. O que
    /// de fato limita o que cada papel faz no banco sao os GRANTS do PostgreSQL, por fluxo. Quem
    /// quisesse burlar o menu nao ganharia privilegio nenhum com isso.
    /// </para>
    /// </remarks>
    private void AplicarPerfil()
    {
        var areas = FugaTES.Aplicacao.Consultas.Seguranca.PerfisAcesso.Areas(perfil);
        bool pode(FugaTES.Aplicacao.Consultas.Seguranca.AreaAcesso a) => (areas & a) == a;

        // OS VALORES FICAM EM LOCAIS, e nao sao relidos de botao.Visible depois. No WinForms,
        // Control.Visible devolve FALSE enquanto a janela nao foi exibida, mesmo logo apos receber
        // true: a propriedade reflete a cadeia de pais, e no construtor o formulario ainda nao
        // esta visivel. Reler dali faria o reempilhamento pular TODOS os botoes - e foi
        // exatamente o que aconteceu na primeira versao deste metodo, com o menu voltando a
        // mostrar os vaos.
        var verConfiguracoes = pode(FugaTES.Aplicacao.Consultas.Seguranca.AreaAcesso.Configuracoes);
        var verCadastro      = pode(FugaTES.Aplicacao.Consultas.Seguranca.AreaAcesso.Cadastro);
        var verSeguranca     = pode(FugaTES.Aplicacao.Consultas.Seguranca.AreaAcesso.Seguranca);

        // O Modulo aparece se o perfil alcanca ALGUM dos tres. Quais deles ele abre e decidido
        // dentro do FrmModulos, que recebe as areas - senao um perfil de MM veria o menu de
        // modulos com ACM e SD e descobriria pelo clique.
        var verModulo =
            pode(FugaTES.Aplicacao.Consultas.Seguranca.AreaAcesso.ModuloAcm) ||
            pode(FugaTES.Aplicacao.Consultas.Seguranca.AreaAcesso.ModuloMm) ||
            pode(FugaTES.Aplicacao.Consultas.Seguranca.AreaAcesso.ModuloSd);

        BtnConfiguracoes.Visible = verConfiguracoes;
        BtnCadastro.Visible      = verCadastro;
        BtnSeguranca.Visible     = verSeguranca;
        BtnModulo.Visible        = verModulo;

        Reempilhar(
        [
            (BtnInicio,        true),
            (BtnConfiguracoes, verConfiguracoes),
            (BtnCadastro,      verCadastro),
            (BtnModulo,        verModulo),
            (BtnSeguranca,     verSeguranca),
        ]);
    }

    /// <summary>
    /// Junta os botoes visiveis do menu logo abaixo do Inicio, sem deixar vao.
    /// </summary>
    /// <remarks>
    /// <para>
    /// O MENU E POSICIONADO EM PIXELS no designer - 74, 114, 154, 194, 234 -, entao esconder um
    /// botao deixava o buraco dele. E o buraco denuncia: ele diz "havia algo aqui" com a mesma
    /// clareza que um botao cinza diria, e esconder existe justamente para nao dizer isso.
    /// </para>
    /// <para>
    /// A base e o passo saem das POSICOES ATUAIS, e nao de constantes repetidas aqui: o WinForms
    /// escala o designer conforme o DPI da estacao, entao 74 e 40 escritos neste metodo estariam
    /// certos so a 96 DPI e empilhariam torto em qualquer outra. Lendo o Inicio e a distancia ate
    /// o segundo botao, a conta acompanha a escala sozinha.
    /// </para>
    /// <para>
    /// O Sair nao entra: ele e ancorado embaixo, separado dos demais de proposito.
    /// </para>
    /// </remarks>
    /// <param name="menu">
    /// Os botoes na ordem do menu, cada um com a visibilidade PRETENDIDA - e nao com o que
    /// <c>Visible</c> devolveria agora. Ver a nota em <see cref="AplicarPerfil"/>.
    /// </param>
    private void Reempilhar((Button Botao, bool Visivel)[] menu)
    {
        // A base e o passo saem das POSICOES DE PROJETO dos dois primeiros, lidas antes de mexer
        // em qualquer uma.
        var topo = BtnInicio.Top;
        var passo = BtnConfiguracoes.Top - BtnInicio.Top;
        if (passo <= 0) passo = BtnInicio.Height;   // defesa: posicoes inesperadas nao viram sobreposicao

        var proximo = topo;
        foreach (var (botao, visivel) in menu)
        {
            if (!visivel) continue;
            botao.Top = proximo;
            proximo += passo;
        }
    }

    private void BtnSeguranca_Click(object? sender, EventArgs e)
    {
        SelecionarBotaoMenu(BtnSeguranca);
        LblTituloConteudo.Text = "Segurança";
        LblResumoConteudo.Text = "Usuários, perfis e permissões, sessões ativas.";

        using var menu = new FrmSeguranca(AbrirAreaSeguranca);
        menu.ShowDialog(this);
    }

    /// <summary>
    /// Abre a area de seguranca escolhida, ou devolve nulo quando ela ainda nao existe.
    /// </summary>
    /// <remarks>
    /// Sem sessao unificada nao ha leitura, e Usuarios tambem devolve nulo: a tela so faz sentido
    /// com o caminho de consulta do ambiente. Dizer "destino ainda nao definido" ali e menos
    /// errado do que abrir uma lista vazia que pareceria um ambiente sem usuarios.
    /// </remarks>
    private Form? AbrirAreaSeguranca(AreaSeguranca area)
        => area switch
        {
            AreaSeguranca.Usuarios => unified?.CreateUsuarios(),
            AreaSeguranca.Perfis   => new FrmPerfis(),
            _ => null,   // Sessoes ainda nao existe: o nulo E a resposta, e FrmSeguranca a anuncia
        };

    /// <summary>
    /// Destinos dos modulos. Retornar null significa "sem destino" e faz a tela avisar.
    /// <para>
    /// So o MM chega aqui: ACM e SD tem submenu proprio e nao passam por este delegate. MM abre os
    /// Pedidos de compra, a mesma tela do botao de Integracoes. Em demonstracao aquele botao ficava
    /// DESABILITADO — o SAP ali e consulta manual por BP —, entao aqui o equivalente e nao ter
    /// destino, em vez de abrir uma busca que a sessao nao faz.
    /// </para>
    /// </summary>
    private Form? AbrirModulo(ModuloFugaTes modulo)
    {
        if(modulo==ModuloFugaTes.Mm)
            return demo is not null ? null : unified?.CreateMm() ?? new FrmPedidosCompraMm();

        return null;
    }

    /// <summary>
    /// Destinos do modulo ACM. Retornar null significa "sem destino" e faz a tela avisar.
    /// <para>
    /// Contrato e Protocolo saiam de dentro de Integracoes em 17/11/2026 e passaram a viver aqui.
    /// Pesagem continua sem destino: a unica tela de pesagens do sistema e a de devolutivas do
    /// Guardian, que e do modulo SD — liga-la sob ACM seria pior que deixar pendente.
    /// </para>
    /// </summary>
    private Form? AbrirEntradaAcm(EntradaAcm entrada)
    {
        if(entrada==EntradaAcm.Contrato)
            return unified is not null ? unified.CreateContracts() : CriarTelaContratosLocal();

        // Fora do modo unificado nao existe leitor de protocolos nem de recebimentos: em
        // Integracoes esses botoes ficavam DESABILITADOS nesse caso, e aqui o equivalente e nao
        // ter destino — a tela avisa em vez de abrir algo vazio.
        if(entrada==EntradaAcm.Protocolo)
            return unified?.CreateProtocols();

        if(entrada==EntradaAcm.Pesagem)
            return unified?.CreateToledoReceipts();

        return null;
    }

    /// <summary>
    /// Tela de contratos fora do modo unificado, com as variantes de demonstracao.
    /// <para>
    /// Esta decisao vinha do botao "Contratos ACM" de Integracoes, removido em 17/11/2026. Ela veio
    /// junto de proposito: apagar o botao e recriar so o caminho feliz teria perdido as variantes
    /// R57, R55, R53 e a mensagem de bloqueio operacional, que so aparecem em demonstracao.
    /// </para>
    /// </summary>
    private Form CriarTelaContratosLocal()=>FrmIntegracoes.CriarTelaContratosLocal(demo);

    private void ConfigureUnifiedHome()
    {
        if(unified is null)return;
        // Estes valores passam a ser o tamanho de RESTAURACAO: o painel abre maximizado. Reafirmar
        // o estado aqui evita que definir Size logo depois desfaca a maximizacao.
        MinimumSize=new Size(960,760);Size=new Size(1100,760);
        WindowState=FormWindowState.Maximized;
        // O ambiente vinha ESCRITO aqui: um desktop de QAS mostraria DEV110.
        //
        // EM 09/11/2026 ESTA CORRECAO ESTAVA PELA METADE, e as duas linhas estavam uma ao lado da
        // outra: o TITULO passou a derivar o ambiente e o RODAPE continuou com "DEV110" escrito.
        // O desktop do QAS130 abriu dizendo "FugaTES — QAS130" na barra e "DEV110 — unificado" no
        // rodape, ao mesmo tempo. Corrigir uma copia e deixar a irma ao lado foi o defeito que
        // mais custou nesta semana.
        Text=Runtime.AmbienteDesktop.Titulo("UNIFICADO — v"+Monitor.UnifiedDesktopSession.Version);
        LblVersao.Text="v"+Monitor.UnifiedDesktopSession.Version;
        LblAmbiente.Text=Runtime.AmbienteDesktop.Nome+" — unificado";
        LblSubtituloSistema.Text="Monitor ACM, contratos e integrações consolidados";
        LblBanco.Text="PostgreSQL físico 5433: leitura";
        LblSap.Text="SAP: bloqueado";
        LblToledo.Text="Toledo: recebimentos / JSON";
        if(!PnlRodape.Controls.Cast<Control>().Any(c=>c.Name=="UnifiedStatus"))
        {
            var footer=new FlowLayoutPanel{Name="UnifiedStatus",Dock=DockStyle.Fill,Padding=new Padding(12,10,0,0),WrapContents=true};
            foreach(var label in new[]{LblAmbiente,LblVersao,LblSap,LblToledo,LblBanco})
            {label.Margin=new Padding(4,2,14,2);footer.Controls.Add(label);}
            PnlRodape.Controls.Add(footer);
        }
        LblResumoConteudo.AutoSize=false;LblResumoConteudo.Size=new Size(Math.Max(500,PnlConteudo.ClientSize.Width-56),150);
        LblResumoConteudo.Anchor=AnchorStyles.Top|AnchorStyles.Left|AnchorStyles.Right;
        LblResumoConteudo.Text=unified.Summary;
        if(connectionStatus.Parent is null)
        {
            connectionStatus.Location=new Point(28,220);connectionStatus.Width=Math.Max(500,PnlConteudo.ClientSize.Width-56);
            PnlConteudo.Controls.Add(connectionStatus);
            var reconnect=new Button{Name="ReconnectPhysicalRead",Text="Conectar / Atualizar leitura",AutoSize=true,Location=new Point(28,325)};
            reconnect.Click+=async(_,_)=>await unified.RefreshConnectionAsync();PnlConteudo.Controls.Add(reconnect);
        }
        ShowPhysicalConnection();
        if(!PnlConteudo.Controls.Cast<Control>().Any(c=>c.Name=="UnifiedModules"))
        {
            var grid=new DataGridView{Name="UnifiedModules",Dock=DockStyle.Bottom,Height=230,ReadOnly=true,AllowUserToAddRows=false,
                AllowUserToDeleteRows=false,RowHeadersVisible=false,AutoSizeColumnsMode=DataGridViewAutoSizeColumnsMode.Fill};
            grid.DataSource=new[]{
                new{Módulo="Monitor ACM / contratos / IntegrationId",Estado="Disponível",Origem="Readback físico privado R165AL"},
                new{Módulo="H4, journal, tentativas e correlação",Estado="Somente leitura",Origem="PostgreSQL 5433; histórico detalhado conforme fonte"},
                new{Módulo="Guardian SOAP / REST / protocolo",Estado="Adapters integrados",Origem="Teste R165AL usa Guardian SIMULADO; sem CREATE real"},
                new{Módulo="Transportadoras / cadastros",Estado="Telas preservadas",Origem="Ações empresariais não ativadas por esta inicialização"},
                new{Módulo="Callback Guardian R4.1",Estado="Compatível",Origem="Código consolidado; nenhum deploy corporativo"},
                new{Módulo="Recebimentos Guardian / Toledo",Estado="Consulta e JSON",Origem="Recebimento persistido DEV5433; devolutiva SAP depende de correlação legítima"}};
            PnlConteudo.Controls.Add(grid);
        }
    }

    private void ShowPhysicalConnection()
    {
        if(unified is null || IsDisposed || Disposing)return;
        if(InvokeRequired){if(IsHandleCreated)BeginInvoke(ShowPhysicalConnection);return;}
        connectionStatus.Text=unified.Connection.Display;
        connectionStatus.ForeColor=unified.Connection.Connected?Color.DarkGreen:Color.DarkRed;
        LblBanco.Text=unified.Connection.Connected?"PostgreSQL 5433: CONECTADO":"PostgreSQL: DESCONECTADO";
    }

    private void MostrarDemo()
    {
        LblAmbiente.Text=File.Exists(Path.Combine(AppContext.BaseDirectory,"Acm.execution.R57.json"))?"Demo R57":File.Exists(Path.Combine(AppContext.BaseDirectory,"Acm.preview.R55.json"))?"Demo R55":File.Exists(Path.Combine(AppContext.BaseDirectory,"Acm.preview.R53.json"))?"Demo R53":demo?.GuardianRead is null?"Demo R50":"Demo R50B";
        LblVersao.Text="Somente leitura";
        LblSap.Text="SAP: manual";
        LblToledo.Visible=false;
        LblBanco.Location=LblToledo.Location;
        LblSubtituloSistema.Text="Consultas manuais — sem sincronização automática";
        LblBanco.Text="PostgreSQL DEV: NÃO CONECTADO";
        if(File.Exists(Path.Combine(AppContext.BaseDirectory,"Acm.execution.R57.json")))
        {
            LblResumoConteudo.Text="R57 — OFFLINE / SEM ESCRITAS\r\n\r\nFluxo começa no POST SAP; próximo contrato informado 1106. Nenhum evento real carregado nesta sessão.\r\nContrato SOAP e protocolo REST em etapas distintas, com reserva durável antes de envio.\r\nCadastros e consultas reais desabilitados nesta sessão. Runtime/journal PostgreSQL não atestados.\r\nNenhum worker/timer iniciado.";
            return;
        }
        LblResumoConteudo.Text="Telas liberadas para teste.\r\n\r\nSAP: consulta manual do BP 20000014 pelo perfil efetivo.\r\nGuardian: consultar o status e o binding manual na tela de Cadastros.\r\n"+(File.Exists(Path.Combine(AppContext.BaseDirectory,"Acm.preview.R55.json"))?"ACM: contrato mestre SOAP e agendamento REST em prévias separadas; nenhum envio.":File.Exists(Path.Combine(AppContext.BaseDirectory,"Acm.preview.R53.json"))?"ACM: prévia REST local; PostgreSQL separado, sem consulta de banco.":"ACM: leitura de banco bloqueada.")+"\r\n\r\nWorkers, timers e escritas automáticas desabilitados.";
    }

    private void BtnSair_Click(object? sender, EventArgs e)
    {
        Close();
    }

    private void SelecionarBotaoMenu(Button botaoSelecionado)
    {
        foreach (var botao in PnlMenuLateral.Controls.OfType<Button>())
        {
            botao.BackColor = botao == botaoSelecionado ? corMenuAtivo : corMenuPadrao;
        }
    }
}
