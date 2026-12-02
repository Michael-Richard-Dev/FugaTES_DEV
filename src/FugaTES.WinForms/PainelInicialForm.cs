namespace FugaTES.WinForms;

public partial class PainelInicialForm : Form
{
    // AS CORES SAO AS DO LOGOTIPO, e nao escolhidas aqui: verde-escuro na lateral, ambar no item
    // ativo. Vivem em IdentidadeVisualFugaTes para a tela de login e esta nao divergirem.
    //
    // O ATIVO ERA BRANCO ate 01/12/2026. O branco destacava, mas nao era da marca: o FugaPET usa
    // um tom MAIS CLARO DA PROPRIA COR da lateral, e o equivalente aqui e o ambar do logotipo.
    private readonly Color corMenuAtivo = IdentidadeVisualFugaTes.Ambar;
    private readonly Color corMenuPadrao = IdentidadeVisualFugaTes.VerdeEscuro;

    /// <summary>Qual item do menu esta marcado agora - ver <see cref="AplicarPilula"/>.</summary>
    private Button? menuSelecionado;

    private readonly Transportadoras.CarrierDesktopLifecycle? carrier;
    private readonly Transportadoras.SafeDemoReadOnlySessionR50? demo;
    private bool carrierStopping,carrierStopped;
    private readonly Monitor.UnifiedDesktopSession? unified;
    private readonly string? perfil;
    private readonly string? usuarioAutenticado;
    private readonly System.Windows.Forms.Timer connectionTimer=new(){Interval=10000};
    private readonly Label connectionStatus=new(){Name="PhysicalConnectionStatus",AutoSize=false,Height=100,
        Anchor=AnchorStyles.Left|AnchorStyles.Top|AnchorStyles.Right,ForeColor=Color.DarkRed};
    /// <param name="perfil">
    /// O perfil de quem entrou, de <see cref="FugaTES.Aplicacao.Consultas.Seguranca.PerfisAcesso"/>.
    /// Nulo ou desconhecido deixa o menu no minimo - ver <see cref="AplicarPerfil"/>.
    /// </param>
    public PainelInicialForm(Transportadoras.CarrierDesktopLifecycle? carrier=null,Transportadoras.SafeDemoReadOnlySessionR50? demo=null,Monitor.UnifiedDesktopSession? unified=null,string? perfil=null,string? usuario=null)
    {
        this.carrier=carrier;this.demo=demo;this.unified=unified;this.perfil=perfil;this.usuarioAutenticado=usuario;
        InitializeComponent();
        MontarLateral();
        MontarBotoesJanela();
        PnlConteudo.Paint += PintarMarcaDagua;
        AplicarPerfil();
        Text=Runtime.AmbienteDesktop.Titulo("v"+typeof(PainelInicialForm).Assembly.GetName().Version?.ToString(3));
        // A PILULA PRECISA REFAZER-SE QUANDO O BOTAO MUDA DE TAMANHO. Aqui, no construtor, os
        // botoes ainda tem a largura do designer (300); a ancoragem so os ajusta a largura real da
        // lateral quando a janela se dispoe. Sem este gancho, o recorte ficaria calculado sobre a
        // largura errada e a pilula sairia cortada na direita.
        foreach(var botaoDoMenu in PnlMenuLateral.Controls.OfType<Button>())
            botaoDoMenu.SizeChanged+=(remetente,_)=>AplicarPilula((Button)remetente!,remetente==menuSelecionado);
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
        // Fora do Inicio o titulo volta e a marca d'agua sai: atras de tabela ou formulario ela
        // atrapalha a leitura em vez de ajudar.
        LblTituloConteudo.Visible = true; LblResumoConteudo.Visible = true;
        mostrarMarcaDagua = false; PnlConteudo.Invalidate();
        // O ESTADO DA CONEXAO E O BOTAO DE RECONECTAR MORAM AQUI desde 01/12/2026, a pedido do
        // operador: o Inicio ficou sendo o logotipo. Abaixo do resumo, que e o texto que explica
        // o que aquele botao vai refazer.
        MostrarConexao(unified is not null, LblResumoConteudo.Bottom + 16);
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
        // A tela de cartoes traz o proprio titulo e cobre a area inteira - ver BtnModulo_Click.
        LblTituloConteudo.Visible = false; LblResumoConteudo.Visible = false;
        mostrarMarcaDagua = false; MostrarConexao(false, 0); PnlConteudo.Invalidate();

        var cartoes = Cadastros.CartoesDeCadastro.Criar();
        cartoes.CartaoEscolhido += (_, categoria) => AbrirCategoriaDeCadastro(categoria);
        MostrarNoConteudo(cartoes);
    }

    /// <summary>
    /// Abre a categoria do cartao escolhido, pelo MESMO menu de sempre.
    /// </summary>
    /// <remarks>
    /// A REGRA DE ORIGEM NAO FOI COPIADA PARA CA: quem decide se a categoria abre a tela do SAP, a
    /// do Guardian ou a de transportadoras em somente-leitura continua sendo
    /// <see cref="FrmCadastros.CriarMenu"/>, que existe justamente para essa decisao viver num
    /// lugar so. O menu e construido, consultado e descartado sem nunca aparecer - os cartoes
    /// tomaram o lugar dele na tela, e nao no raciocinio.
    /// </remarks>
    private void AbrirCategoriaDeCadastro(Transportadoras.MasterdataR3.CategoriaMasterdataR3 categoria)
    {
        var destinoDa = FrmCadastros.DestinoDaCategoria(
            carrier,
            demo,
            unified is null ? null : new Func<Transportadoras.MasterdataR3.FrmTransportadoraMasterdata>(unified.CreateCarriers),
            somenteLeitura: unified is not null);
        using var destino = destinoDa(categoria);
        destino.ShowDialog(this);
    }

    /// <summary>
    /// Mostra os modulos em cartoes NA AREA DE CONTEUDO, como o FugaPET faz.
    /// </summary>
    /// <remarks>
    /// <para>
    /// ATE 01/12/2026 ISTO ABRIA UMA CAIXA DE DIALOGO (<see cref="FrmModulos"/>) com tres botoes
    /// empilhados por cima do painel. O operador pediu o padrao do FugaPET, onde a area de
    /// conteudo troca e a lateral continua a vista - ver <see cref="Modulos.CartoesDeModulos"/>.
    /// </para>
    /// <para>
    /// O QUE ABRE CADA MODULO NAO MUDOU DE LUGAR: ACM e SD tem submenu proprio, e so o MM abre uma
    /// tela direto, pelo mesmo <see cref="AbrirModulo"/> de antes. Os cartoes so escolhem; quem
    /// sabe abrir continua sendo o painel.
    /// </para>
    /// </remarks>
    private void BtnModulo_Click(object? sender, EventArgs e)
    {
        SelecionarBotaoMenu(BtnModulo);
        LblTituloConteudo.Text = "Módulo";
        LblResumoConteudo.Text = "ACM, MM e SD.";
        // A tela de cartoes traz o proprio titulo e cobre a area inteira: os dois rotulos do painel
        // apareceriam por baixo dela, pela metade. A marca d'agua sai pelo mesmo motivo de sempre.
        LblTituloConteudo.Visible = false; LblResumoConteudo.Visible = false;
        mostrarMarcaDagua = false; MostrarConexao(false, 0); PnlConteudo.Invalidate();

        // sdDisponivel espelha o que Integracoes fazia: os botoes de SD ficavam desabilitados em
        // sessao de demonstracao. Aqui isso vira o selo do cartao.
        var cartoes = Modulos.CartoesDeModulos.Criar(
            FugaTES.Aplicacao.Consultas.Seguranca.PerfisAcesso.Areas(perfil),
            modulo => modulo == ModuloFugaTes.Acm || demo is null);
        cartoes.CartaoEscolhido += (_, modulo) => AbrirModuloEscolhido(modulo);
        MostrarNoConteudo(cartoes);
    }

    /// <summary>Abre o destino do cartao escolhido - a mesma regra que o menu antigo usava.</summary>
    private void AbrirModuloEscolhido(ModuloFugaTes modulo)
    {
        // ACM e SD tem submenu proprio. Eles nao passam pelo delegate porque nao sao destinos: sao
        // outros menus. So o MM abre uma tela direto.
        if (modulo == ModuloFugaTes.Acm)
        {
            using var acm = new FrmModuloAcm(AbrirEntradaAcm);
            acm.ShowDialog(this);
            return;
        }

        if (modulo == ModuloFugaTes.Sd)
        {
            using var sd = new FrmModuloSd(demo is null);
            sd.ShowDialog(this);
            return;
        }

        using var destino = AbrirModulo(modulo);
        if (destino is not null)
        {
            destino.ShowDialog(this);
            return;
        }

        MessageBox.Show(this, $"Módulo {FrmModulos.NomeModulo(modulo)}: destino ainda não definido.",
            "Módulos", MessageBoxButtons.OK, MessageBoxIcon.Information);
    }

    /// <summary>
    /// Poe uma tela na area de conteudo, tirando a anterior; nulo devolve a area aos rotulos.
    /// </summary>
    /// <remarks>
    /// O controle anterior e DESCARTADO, e nao so removido: ele carrega fontes e pinceis proprios,
    /// e um painel que fosse e voltasse ao menu de modulos a tarde inteira deixaria uma pilha deles
    /// viva ate o programa fechar.
    /// </remarks>
    private void MostrarNoConteudo(Control? tela)
    {
        if (vistaDoConteudo is not null)
        {
            PnlConteudo.Controls.Remove(vistaDoConteudo);
            vistaDoConteudo.Dispose();
            vistaDoConteudo = null;
        }

        if (tela is null)
        {
            LblTituloConteudo.Visible = true;
            LblResumoConteudo.Visible = true;
            return;
        }

        vistaDoConteudo = tela;
        PnlConteudo.Controls.Add(tela);
        tela.BringToFront();
    }

    private Control? vistaDoConteudo;

    /// <summary>
    /// F1, F2 e F3 chegam aos cartoes de modulo mesmo com o foco no menu lateral.
    /// </summary>
    /// <remarks>
    /// Sem isto o atalho escrito no cartao so funcionaria depois de clicar dentro da area de
    /// conteudo, que e justamente o clique que o atalho existe para evitar.
    /// </remarks>
    protected override bool ProcessCmdKey(ref Message mensagem, Keys tecla)
    {
        if (vistaDoConteudo is Controles.TelaDeCartoes cartoes && cartoes.TentarAtalho(tecla))
            return true;
        return base.ProcessCmdKey(ref mensagem, tecla);
    }

    // Abre o menu de seguranca (Usuarios, e Perfis e permissoes). Linha por linha
    // igual ao BtnModulo_Click acima, e de proposito: os dois sao menus abertos do painel, e um
    // deles marcar o botao lateral enquanto o outro nao marcasse apareceria como defeito.
    //
    // AbrirAreaSeguranca continua devolvendo Form? porque CreateUsuarios devolve nulo sem sessao
    // unificada. O nulo E a resposta "esta area ainda nao existe", e nao um esquecimento: desde
    // 02/12/2026 o cartao ja mostra isso no selo, antes do clique, e o aviso depois do clique
    // ficou como ultima linha de defesa.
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
        LblResumoConteudo.Text = "Usuários, perfis e permissões.";
        // A tela de cartoes traz o proprio titulo e cobre a area inteira - ver BtnModulo_Click.
        LblTituloConteudo.Visible = false; LblResumoConteudo.Visible = false;
        mostrarMarcaDagua = false; MostrarConexao(false, 0); PnlConteudo.Invalidate();

        var cartoes = Seguranca.CartoesDeSeguranca.Criar(AreaSegurancaTemDestino);
        cartoes.CartaoEscolhido += (_, area) => AbrirAreaDeSeguranca(area);
        MostrarNoConteudo(cartoes);
    }

    /// <summary>
    /// A area tem destino AGORA? E o que o selo de cada cartao mostra.
    /// </summary>
    /// <remarks>
    /// <para>
    /// SAO DUAS LISTAS SOBRE O MESMO ENUM, esta e a de <see cref="AbrirAreaSeguranca"/>, e isso foi
    /// deliberado. O caminho obvio - perguntar ao proprio AbrirAreaSeguranca se ele devolve nulo -
    /// significaria CONSTRUIR a tela de usuarios so para descartar: o construtor dela monta a
    /// janela inteira e pode abrir a conexao do ambiente. Montar e jogar fora uma janela que
    /// ninguem vai ver, a cada vez que o menu abre, e pior do que a repeticao de uma linha.
    /// </para>
    /// <para>
    /// Elas ficam coladas de proposito, e a regra e uma so: Usuarios depende da sessao unificada,
    /// que e quem abre a leitura do ambiente. Mexeu em uma, mexa na outra.
    /// </para>
    /// </remarks>
    private bool AreaSegurancaTemDestino(AreaSeguranca area)
        => area switch
        {
            AreaSeguranca.Usuarios => unified is not null,
            AreaSeguranca.Perfis => true,
            _ => false,
        };

    /// <summary>Abre a area do cartao escolhido, ou anuncia que ela ainda nao tem destino.</summary>
    private void AbrirAreaDeSeguranca(AreaSeguranca area)
    {
        using var destino = AbrirAreaSeguranca(area);
        if (destino is not null)
        {
            destino.ShowDialog(this);
            return;
        }

        MessageBox.Show(this, $"{AreasSeguranca.Nome(area)}: destino ainda não definido.",
            "Segurança", MessageBoxButtons.OK, MessageBoxIcon.Information);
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
            _ => null,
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

        // O INICIO VIRA O LOGO AO CENTRO, como no padrao do FugaPET.
        //
        // O QUE SAIU DA TELA e o texto longo do resumo e a grade de modulos. A grade era TEXTO
        // FIXO - seis linhas escritas no codigo, sem dado vivo -, entao esconde-la nao tira
        // informacao que alguem consulte; o resumo continua disponivel em Configuracoes.
        //
        // O QUE FICOU e a linha de estado da conexao e o botao de reconectar, porque sao FUNCAO e
        // nao decoracao: e por aquele botao que a leitura e refeita. Eles sobem para o topo, em
        // uma linha so, e o resto da area e do logo.
        LblTituloConteudo.Visible=false;
        LblResumoConteudo.Visible=false;
        mostrarMarcaDagua=true;PnlConteudo.Invalidate();
        // O ESTADO DA CONEXAO E O BOTAO DE RECONECTAR FORAM PARA CONFIGURACOES. O Inicio e o
        // logotipo, como no FugaPET, e o estado continua visivel no rodape - "PostgreSQL 5433:
        // CONECTADO" -, que e onde o FugaPET tambem o mostra.
        MostrarConexao(false,0);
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
            grid.Visible=false;   // construida mas escondida: o Inicio e o logo (ver acima)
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
        // SAIR DO MODULO TIRA OS CARTOES, aqui e nao em cada clique: todos os botoes do menu
        // passam por este metodo, e espalhar a limpeza por eles deixaria a tela de cartoes por
        // baixo da proxima em qualquer handler que alguem esquecesse de atualizar.
        if (botaoSelecionado != BtnModulo && vistaDoConteudo is not null) MostrarNoConteudo(null);
        menuSelecionado = botaoSelecionado;
        foreach (var botao in PnlMenuLateral.Controls.OfType<Button>())
        {
            var ativo = botao == botaoSelecionado;
            botao.BackColor = ativo ? corMenuAtivo : corMenuPadrao;
            // O ITEM ATIVO E BRANCO EM NEGRITO sobre a pilula ambar, a pedido do operador em
            // 02/12/2026. Antes era verde-escuro, escolhido por contraste - e a conta diz que o
            // verde lia melhor: sobre o ambar #E8A33C ele da 4,3:1, e o branco da 2,2:1.
            //
            // O PEDIDO FOI MANTIDO MESMO ASSIM, e a razao nao e so "o operador quis": o FugaPET faz
            // exatamente isto - texto quase branco sobre a pilula laranja, medido na tela dele em
            // 2,4:1 -, e quem opera os dois sistemas lado a lado compara as duas telas, nao as duas
            // contas. O negrito, que ficou, e o que segura a leitura nesse contraste.
            botao.ForeColor = Color.White;
            botao.Font = new Font(botao.Font, ativo ? FontStyle.Bold : FontStyle.Regular);
            botao.Image = Glifo(IconeDoMenu(botao), Color.White, negrito: ativo);
            AplicarPilula(botao, ativo);
        }
    }

    /// <summary>
    /// Recorta o botao marcado em forma de pilula, como a do FugaPET; os outros voltam inteiros.
    /// </summary>
    /// <remarks>
    /// <para>
    /// E UM RECORTE, e nao uma pintura por cima. Num <see cref="Button"/> o evento Paint corre
    /// DEPOIS do desenho do proprio controle: o que fosse pintado ali cobriria o texto e o icone, e
    /// redesenha-los a mao seria reescrever o alinhamento, a fonte em negrito e o espacamento que o
    /// WinForms ja resolve. Recortando a regiao, o botao se pinta como sempre e os cantos passam a
    /// mostrar o verde da lateral.
    /// </para>
    /// <para>
    /// A REGIAO ANTERIOR E DESCARTADA. Cada <see cref="Region"/> segura um recurso do GDI, e o
    /// WinForms nao libera a que estava ali: sem este descarte, cada clique no menu deixaria um
    /// para tras pelo tempo em que a janela ficasse aberta.
    /// </para>
    /// </remarks>
    private void AplicarPilula(Button botao, bool ativo)
    {
        var anterior = botao.Region;
        if (ativo && botao.ClientSize.Width > 8 && botao.ClientSize.Height > 8)
        {
            using var caminho = CaminhoDaPilula(botao.ClientRectangle);
            botao.Region = new Region(caminho);
        }
        else
        {
            botao.Region = null;
        }
        anterior?.Dispose();
    }

    /// <summary>O contorno da pilula do item marcado, nas proporcoes medidas no FugaPET.</summary>
    /// <remarks>
    /// Na tela do FugaPET a pilula mede 319x62 numa lateral de 337, numa linha de 78, com o canto
    /// arredondado em cerca de 7px. Isso e 2,7% da largura de folga de cada lado, 10% da altura da
    /// linha em cima e embaixo, e um raio de 12% da altura da pilula. Guardo a PROPORCAO e nao os
    /// pixels: a nossa linha e menor (52 contra 78), e o WinForms ainda escala tudo pelo DPI da
    /// estacao - 9 e 8 escritos aqui estariam certos so numa tela.
    /// </remarks>
    private static System.Drawing.Drawing2D.GraphicsPath CaminhoDaPilula(Rectangle area)
    {
        var folgaX = Math.Max(2, (int)Math.Round(area.Width * 0.027f));
        var folgaY = Math.Max(2, (int)Math.Round(area.Height * 0.103f));
        var corpo = Rectangle.Inflate(area, -folgaX, -folgaY);
        var raio = Math.Max(2, Math.Min(corpo.Height / 2, (int)Math.Round(corpo.Height * 0.12f)));
        var diametro = raio * 2;

        var caminho = new System.Drawing.Drawing2D.GraphicsPath();
        caminho.AddArc(corpo.Left, corpo.Top, diametro, diametro, 180, 90);
        caminho.AddArc(corpo.Right - diametro, corpo.Top, diametro, diametro, 270, 90);
        caminho.AddArc(corpo.Right - diametro, corpo.Bottom - diametro, diametro, diametro, 0, 90);
        caminho.AddArc(corpo.Left, corpo.Bottom - diametro, diametro, diametro, 90, 90);
        caminho.CloseFigure();
        return caminho;
    }

    /// <summary>
    /// A marca no topo da lateral e o bloco de quem entrou, embaixo - como no padrao do FugaPET.
    /// </summary>
    /// <remarks>
    /// <para>
    /// O LOGOTIPO VEM DO ARQUIVO, na versao clara - ver
    /// <see cref="IdentidadeVisualFugaTes.CarregarLogoClaro"/>. Ate 01/12/2026 a marca era
    /// ESCRITA aqui ("Fuga" branco + "TES" ambar) porque o PNG distribuido tem o texto em carvao
    /// (#3E4140), que some sobre o verde-escuro da lateral, e nao havia um PNG claro. Repintar so
    /// os pixels de carvao resolveu isso sem arquivo novo, e a marca de verdade subiu para o topo.
    /// </para>
    /// <para>
    /// O BLOCO TEM O TAMANHO DO FugaPET: 41px de altura, a 22px do topo, medidos na tela dele. A
    /// largura sai da proporcao do logotipo (900x318), o que da 116px - um pixel do bloco de la.
    /// </para>
    /// <para>
    /// A ESCRITA CONTINUA COMO RESERVA, para quando o PNG nao tiver sido distribuido:
    /// <c>CarregarLogoClaro</c> devolve nulo nesse caso, e uma lateral sem marca e melhor que um
    /// painel que nao abre por falta de uma imagem.
    /// </para>
    /// </remarks>
    private void MontarLateral()
    {
        var logotipoClaro = IdentidadeVisualFugaTes.CarregarLogoClaro();
        const int alturaMarca = 41;
        var marca = new Label
        {
            AutoSize = false,
            Location = new Point(26, logotipoClaro is null ? 30 : 22),
            Size = logotipoClaro is null
                ? new Size(PnlMenuLateral.Width - 40, 44)
                : new Size((int)Math.Round(alturaMarca * logotipoClaro.Width / (float)logotipoClaro.Height), alturaMarca),
            Font = new Font("Segoe UI", 19F, FontStyle.Bold),
            ForeColor = Color.White,
            BackColor = Color.Transparent,
            TextAlign = ContentAlignment.MiddleLeft,
            Text = "FugaTES",
        };
        // Na reserva, o "TES" em ambar e pintado por cima do rotulo branco: dois Labels encostados
        // mudariam de lugar com a fonte do sistema, e um UseCompatibleTextRendering diferente
        // separaria as duas metades. Pintar e o unico jeito de a juncao nao depender de medida.
        marca.Paint += (_, e) =>
        {
            e.Graphics.Clear(IdentidadeVisualFugaTes.VerdeEscuro);
            if (logotipoClaro is not null)
            {
                e.Graphics.InterpolationMode = System.Drawing.Drawing2D.InterpolationMode.HighQualityBicubic;
                e.Graphics.PixelOffsetMode = System.Drawing.Drawing2D.PixelOffsetMode.HighQuality;
                e.Graphics.DrawImage(logotipoClaro, new Rectangle(0, 0, marca.Width, marca.Height));
                return;
            }
            var largura = TextRenderer.MeasureText(e.Graphics, "Fuga", marca.Font, Size.Empty, TextFormatFlags.NoPadding).Width;
            TextRenderer.DrawText(e.Graphics, "Fuga", marca.Font, new Point(0, 8), Color.White, TextFormatFlags.NoPadding);
            TextRenderer.DrawText(e.Graphics, "TES", marca.Font, new Point(largura, 8), IdentidadeVisualFugaTes.Ambar, TextFormatFlags.NoPadding);
        };
        PnlMenuLateral.Controls.Add(marca);

        // QUEM ENTROU, no pe da lateral. Acima do Sair, para o ultimo item do menu continuar
        // sendo o de sair - e nao um bloco de texto que ninguem clica.
        var quem = new Label
        {
            AutoSize = false,
            Location = new Point(26, PnlMenuLateral.Height - 150),
            Size = new Size(PnlMenuLateral.Width - 40, 26),
            Anchor = AnchorStyles.Left | AnchorStyles.Bottom,
            BackColor = Color.Transparent,
            ForeColor = Color.White,
            Font = new Font("Segoe UI", 10.5F, FontStyle.Bold),
            TextAlign = ContentAlignment.MiddleLeft,
            Text = string.IsNullOrWhiteSpace(usuarioAutenticado) ? "—" : usuarioAutenticado,
        };
        var papel = new Label
        {
            AutoSize = false,
            Location = new Point(26, PnlMenuLateral.Height - 122),
            Size = new Size(PnlMenuLateral.Width - 40, 26),
            Anchor = AnchorStyles.Left | AnchorStyles.Bottom,
            BackColor = Color.Transparent,
            ForeColor = IdentidadeVisualFugaTes.Ambar,
            Font = new Font("Segoe UI", 9F),
            TextAlign = ContentAlignment.MiddleLeft,
            Text = FugaTES.Aplicacao.Consultas.Seguranca.PerfisAcesso.Conhecido(perfil) ? "• " + perfil : "• sem perfil",
        };
        PnlMenuLateral.Controls.Add(quem);
        PnlMenuLateral.Controls.Add(papel);
    }

    /// <summary>
    /// Mostra ou esconde o estado da conexao e o botao de reconectar, e os posiciona.
    /// </summary>
    /// <remarks>
    /// OS DOIS ANDAM JUNTOS, de proposito: um botao "Conectar" sem o estado ao lado obriga quem
    /// clicou a adivinhar se funcionou. Eles vivem em Configuracoes desde 01/12/2026, a pedido do
    /// operador - o Inicio e o logotipo. O estado tambem continua no rodape, resumido.
    /// </remarks>
    private void MostrarConexao(bool visivel, int topo)
    {
        connectionStatus.Visible = visivel;
        if (visivel) connectionStatus.Location = new Point(28, topo);

        if (PnlConteudo.Controls.Cast<Control>().FirstOrDefault(c => c.Name == "ReconnectPhysicalRead") is not Button reconectar) return;
        reconectar.Visible = visivel;
        if (visivel) reconectar.Location = new Point(28, connectionStatus.Bottom + 12);
    }

    private Button? btnRestaurar;

    /// <summary>
    /// Minimizar, maximizar/restaurar e fechar, dentro do cabecalho - como no FugaPET.
    /// </summary>
    /// <remarks>
    /// <para>
    /// A JANELA PERDE A BORDA e abre ocupando o monitor inteiro, e por isso estes botoes existem:
    /// sem barra de titulo nao ha o X do Windows. A ORDEM IMPORTA, e e a mesma licao da tela de
    /// login: o FormBorderStyle vem ANTES do WindowState, porque os limites do maximizado saem do
    /// estilo da janela. Trocar depois prende a janela a area de trabalho e deixa uma faixa onde
    /// estava a barra de tarefas.
    /// </para>
    /// <para>
    /// O FECHAR TEM REALCE VERMELHO no passar do mouse, e os outros dois nao. E a convencao do
    /// proprio Windows, e aqui ela vale mais do que em qualquer app: fechar o painel encerra a
    /// sessao de quem entrou.
    /// </para>
    /// </remarks>
    private void MontarBotoesJanela()
    {
        FormBorderStyle = FormBorderStyle.None;
        WindowState = FormWindowState.Maximized;

        Button Criar(string glifo, int ordem, Color realce, EventHandler aoClicar)
        {
            var botao = new Button
            {
                Text = glifo,
                Font = new Font("Segoe MDL2 Assets", 9F),
                ForeColor = Color.White,
                BackColor = IdentidadeVisualFugaTes.Verde,
                FlatStyle = FlatStyle.Flat,
                // ALTURA INTEIRA DO CABECALHO, como no FugaPET: o realce vira uma coluna de ponta
                // a ponta em vez de um quadrado solto no meio da barra.
                Size = new Size(46, PnlCabecalho.ClientSize.Height),
                Anchor = AnchorStyles.Top | AnchorStyles.Right,
                TabStop = false,
            };
            botao.FlatAppearance.BorderSize = 0;
            botao.FlatAppearance.MouseOverBackColor = realce;
            // O CLIQUE TAMBEM, senao o padrao escurece por conta propria e desfaz o cuidado de
            // cima: o realce do passar do mouse ficaria sutil e o do clique, um bloco preto.
            botao.FlatAppearance.MouseDownBackColor = ControlPaint.Dark(realce, 0.05f);
            botao.Location = new Point(PnlCabecalho.ClientSize.Width - 46 * ordem, 0);
            botao.Click += aoClicar;
            PnlCabecalho.Controls.Add(botao);
            botao.BringToFront();
            return botao;
        }

        // O REALCE E O VERDE-ESCURO, NOS TRES, e o botao ocupa a ALTURA INTEIRA do cabecalho.
        //
        // MEDIDO NAS DUAS CAPTURAS, em 01/12/2026, depois de eu errar duas vezes:
        //
        //                   largura  altura   fundo -> realce
        //   FugaTES (antes)   46       32     #869A5F -> #768952
        //   FugaPET           48       60     #C84E0A -> #A03705
        //
        // O do FugaPET preenche o cabecalho e escurece bastante; o meu tinha 32px num cabecalho de
        // 74 e ficava um quadrado FLUTUANDO no meio da barra - e um quadrado solto chama mais
        // atencao do que uma coluna que vai de ponta a ponta, por menos contraste que tenha.
        //
        // Primeiro eu usei VerdeEscuro e achei que o problema fosse a cor; troquei por um tom
        // suave e o problema continuou, porque nunca tinha sido a cor: era a ALTURA. So medindo
        // os dois lado a lado isso apareceu.
        //
        // O FECHAR USA A MESMA COR, sem vermelho. O vermelho era convencao do Windows, mas aqui a
        // barra e da marca e a decisao e de quem opera.
        var realce = IdentidadeVisualFugaTes.VerdeEscuro;

        Criar("", 1, realce, (_, _) => Close());
        btnRestaurar = Criar("", 2, realce, (_, _) =>
        {
            WindowState = WindowState == FormWindowState.Maximized
                ? FormWindowState.Normal
                : FormWindowState.Maximized;
            AtualizarGlifoRestaurar();
        });
        Criar("", 3, realce, (_, _) => WindowState = FormWindowState.Minimized);
        AtualizarGlifoRestaurar();
    }

    /// <summary>O glifo alterna com o estado: quadrado para maximizar, duplo para restaurar.</summary>
    /// <remarks>
    /// Um glifo fixo mentiria metade do tempo - e e o tipo de mentira que ninguem reporta como
    /// defeito, so acha o programa estranho.
    /// </remarks>
    private void AtualizarGlifoRestaurar()
    {
        if (btnRestaurar is null) return;
        btnRestaurar.Text = WindowState == FormWindowState.Maximized ? "" : "";
    }

    private Image? logotipo;

    /// <summary>
    /// Desenha o logotipo ao centro da area de conteudo, como no padrao do FugaPET.
    /// </summary>
    /// <remarks>
    /// <para>
    /// PINTADO NO FUNDO, e nao um PictureBox. Um controle no meio da area tomaria o lugar e
    /// precisaria ser escondido toda vez que outra secao do painel fosse aberta; pintando no
    /// Paint, ele e fundo, e qualquer coisa que o painel coloque por cima simplesmente aparece
    /// por cima.
    /// </para>
    /// <para>
    /// SO NO INICIO. As outras secoes trocam o conteudo e chamam Invalidate; a marca d'agua
    /// atras de uma tabela ou de um formulario atrapalharia a leitura em vez de ajudar.
    /// </para>
    /// <para>
    /// O logotipo e o ARQUIVO, aqui, e nao a marca escrita da lateral: sobre branco o carvao do
    /// texto dele le bem, que e justamente o que nao acontece sobre o verde-escuro.
    /// </para>
    /// </remarks>
    private void PintarMarcaDagua(object? remetente, PaintEventArgs e)
    {
        if(!mostrarMarcaDagua)return;
        logotipo ??= IdentidadeVisualFugaTes.CarregarLogo();
        if(logotipo is null)return;

        // Um terco da largura util, com teto: numa tela larga o logo nao deve virar um painel de
        // propaganda, e numa estreita nao deve encostar nas bordas.
        var largura = Math.Min(460, Math.Max(240, PnlConteudo.ClientSize.Width / 3));
        var altura = (int)(largura * (logotipo.Height / (float)logotipo.Width));
        var destino = new Rectangle(
            (PnlConteudo.ClientSize.Width - largura) / 2,
            (PnlConteudo.ClientSize.Height - altura) / 2,
            largura, altura);

        e.Graphics.InterpolationMode = System.Drawing.Drawing2D.InterpolationMode.HighQualityBicubic;
        e.Graphics.DrawImage(logotipo, destino);
    }

    private bool mostrarMarcaDagua;

    /// <summary>O glifo de cada entrada do menu, em Segoe MDL2 Assets.</summary>
    /// <remarks>
    /// A fonte de icones do proprio Windows, ja usada na tela de login. Nao traz arquivo novo para
    /// distribuir nem depende de recurso que possa faltar na pasta instalada.
    /// </remarks>
    private char IconeDoMenu(Button botao)
        => botao == BtnInicio        ? ''   // casa
         : botao == BtnConfiguracoes ? ''   // engrenagem
         : botao == BtnCadastro      ? ''   // pessoa
         : botao == BtnModulo        ? ''   // caixa
         : botao == BtnSeguranca     ? ''   // cadeado
         : botao == BtnSair          ? ''   // sair
         : ' ';

    /// <summary>
    /// Desenha um glifo como imagem, para entrar no <c>Image</c> do botao.
    /// </summary>
    /// <remarks>
    /// <para>
    /// POR QUE IMAGEM, e nao texto. Um botao so tem UMA fonte, e Segoe MDL2 Assets nao tem letras
    /// latinas: por o icone no Text faria o rotulo virar quadradinhos. Um Label filho com a fonte
    /// de icones comeria o clique naquela area. Como imagem, o icone convive com o texto na fonte
    /// normal e o botao inteiro continua clicavel.
    /// </para>
    /// <para>
    /// POR QUE CONTORNO, e nao DrawString. Ate 02/12/2026 isto desenhava o glifo com
    /// ClearTypeGridFit num mapa TRANSPARENTE - e o ClearType exige fundo opaco. Sem ele o GDI+
    /// compoe contra preto e devolve franja colorida: dos 112 pixels do glifo da casa, apenas 12
    /// eram realmente brancos; o resto era vermelho, azul e preto. Sobre o verde-escuro aquilo
    /// passava por serrilhado; sobre o ambar do item ativo ficou visivel, e foi o que o operador
    /// chamou de "nao esta bem branco". Enchendo o CONTORNO do glifo, todo pixel sai na cor pedida.
    /// </para>
    /// <para>
    /// O NEGRITO E FALSO, porque a fonte de icones nao tem negrito: o contorno e engrossado por
    /// fora, com junta arredondada para o traco nao ganhar bico. As espessuras sairam de medicao, e
    /// nao de gosto - 0,8 reproduz o peso que o ClearType dava (113 contra 112 na casa, 162 contra
    /// 162 na engrenagem), e 1,8 pesa cerca de 40% mais, que e o que da para ver de longe.
    /// </para>
    /// <para>
    /// O DESLOCAMENTO DE 2px EM X tambem e medido: GenericTypographic nao inclui o avanco lateral
    /// que o DrawString usava, e sem ele o icone andaria 2px para a esquerda - desalinhado dos
    /// outros cinco.
    /// </para>
    /// </remarks>
    private static Image Glifo(char glifo, Color cor, bool negrito = false)
    {
        var mapa = new Bitmap(22, 22);
        using var g = Graphics.FromImage(mapa);
        g.SmoothingMode = System.Drawing.Drawing2D.SmoothingMode.AntiAlias;

        using var familia = new FontFamily("Segoe MDL2 Assets");
        using var caminho = new System.Drawing.Drawing2D.GraphicsPath();
        caminho.AddString(glifo.ToString(), familia, (int)FontStyle.Regular, 13F * g.DpiY / 72F,
            new PointF(2, 0), StringFormat.GenericTypographic);

        using var pincel = new SolidBrush(cor);
        g.FillPath(pincel, caminho);

        using var caneta = new Pen(cor, negrito ? 1.8F : 0.8F)
        {
            LineJoin = System.Drawing.Drawing2D.LineJoin.Round,
        };
        g.DrawPath(caneta, caminho);
        return mapa;
    }
}
