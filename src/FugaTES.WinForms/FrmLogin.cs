using FugaTES.WinForms.Autenticacao;

namespace FugaTES.WinForms;

/// <summary>
/// Tela de login do FugaTES, no mesmo desenho das telas irmas (FugaPET e FugaAgro): fundo na cor
/// da marca com vinheta, cartao branco centralizado, logo no topo.
/// <para>
/// A LARGURA DO CARTAO E DERIVADA DO CONTEUDO, nao cravada em pixels. Em 17/11/2026 a tela irma do
/// FugaPET cortava "Acesso ao Sistema" num notebook 2560x1600 a 150% exatamente por ter 600px
/// fixos: as fontes acompanham o DPI, pixels cravados nao. Esta ja nasce medindo o texto.
/// </para>
/// </summary>
public sealed class FrmLogin : Form
{
    private readonly IAutenticadorUsuario? autenticador;

    private readonly Panel cartao = new() { BackColor = Color.White };

    /// <summary>Logo no topo do cartao, desenhado sem moldura — a apresentacao do FugaPET.</summary>
    private readonly Panel areaMarca = new() { BackColor = Color.White };
    private Image? logotipo;
    private readonly Label titulo = new() { Text = "Acesso ao Sistema", TextAlign = ContentAlignment.MiddleCenter, AutoSize = false };
    private readonly Label subtitulo = new() { Text = "Informe suas credenciais para continuar", TextAlign = ContentAlignment.MiddleCenter, AutoSize = false };
    private readonly Label rotuloUsuario = new() { Text = "Usuário", AutoSize = false };
    private readonly Label rotuloSenha = new() { Text = "Senha", AutoSize = false };
    private readonly TextBox usuario = new() { BorderStyle = BorderStyle.None };
    private readonly TextBox senha = new() { BorderStyle = BorderStyle.None, UseSystemPasswordChar = true, PlaceholderText = "Digite a senha" };
    private readonly Panel caixaUsuario = new();
    private readonly Panel caixaSenha = new();
    private readonly Label iconeUsuario = new() { Text = "", TextAlign = ContentAlignment.MiddleCenter, AutoSize = false };
    private readonly Label iconeSenha = new() { Text = "", TextAlign = ContentAlignment.MiddleCenter, AutoSize = false };
    private readonly Label mensagem = new() { TextAlign = ContentAlignment.MiddleCenter, AutoSize = false };
    private readonly Button entrar = new() { Text = "Entrar", FlatStyle = FlatStyle.Flat };
    private readonly Button sair = new() { Text = "Sair", FlatStyle = FlatStyle.Flat };
    private readonly Label rodape = new() { Text = "FugaTES • Integrações SAP / Guardian", TextAlign = ContentAlignment.MiddleCenter, AutoSize = false };

    /// <summary>Nome do usuario que entrou. Vazio enquanto ninguem entrou.</summary>
    public string UsuarioAutenticado { get; private set; } = string.Empty;

    /// <summary>Perfil de quem entrou. Vazio enquanto ninguem entrou.</summary>
    /// <remarks>
    /// E o que o painel usa para montar o menu. Vazio nao e "tudo liberado": PerfisAcesso.Areas
    /// devolve Nenhuma para perfil desconhecido, e o painel entao nao mostra area nenhuma alem do
    /// Inicio. Abrir menos e o desfecho certo quando nao se sabe quem entrou.
    /// </remarks>
    public string PerfilAutenticado { get; private set; } = string.Empty;

    /// <param name="autenticador">
    /// Quem confere a senha. NULO significa que esta estacao nao tem caminho de consulta aos
    /// usuarios — a tela diz isso com todas as letras em vez de deixar entrar sem conferir.
    /// </param>
    public FrmLogin(IAutenticadorUsuario? autenticador = null)
    {
        this.autenticador = autenticador;

        // O Text continua sendo definido mesmo sem barra de titulo: ele e o que aparece no botao
        // da barra de tarefas e no Alt+Tab, e e por ele que se sabe QUAL ambiente esta na tela.
        Text = Runtime.AmbienteDesktop.Titulo("Acesso");
        StartPosition = FormStartPosition.CenterScreen;

        // TELA CHEIA DE VERDADE, cobrindo a barra de tarefas.
        //
        // A tela ja era Maximized, e so isso nao bastava: com borda, o maximizar respeita a area
        // de TRABALHO, entao sobrava a barra de titulo em cima e a barra de tarefas embaixo. Quem
        // tira as duas e o FormBorderStyle.None - uma janela sem borda, maximizada, ocupa o
        // retangulo inteiro do monitor.
        //
        // A ORDEM IMPORTA. O FormBorderStyle vem ANTES do WindowState porque os limites do
        // maximizado sao calculados a partir do estilo da janela. Trocar o estilo depois de ela ja
        // estar maximizada deixa a janela presa ao tamanho da area de trabalho - a borda some e a
        // faixa da barra de tarefas fica preta.
        //
        // SAIR CONTINUA POSSIVEL sem barra de titulo: o botao Sair esta na tela e e o CancelButton,
        // entao o Esc tambem fecha. Sem isso, uma janela sem borda seria uma janela sem saida.
        FormBorderStyle = FormBorderStyle.None;
        WindowState = FormWindowState.Maximized;
        MinimumSize = new Size(720, 560);
        DoubleBuffered = true;
        Font = Fonte(12F);

        MontarCartao();
        AplicarEstilo();

        entrar.Click += async (_, _) => await TentarEntrarAsync();
        sair.Click += (_, _) => { DialogResult = DialogResult.Cancel; Close(); };
        AcceptButton = entrar;
        CancelButton = sair;

        Resize += (_, _) => { PosicionarCartao(); Invalidate(); };
        Shown += (_, _) => { PosicionarCartao(); usuario.Focus(); };
    }

    protected override void OnPaintBackground(PaintEventArgs e)
        => IdentidadeVisualFugaTes.PintarFundo(e.Graphics, ClientRectangle);

    private void MontarCartao()
    {
        logotipo = IdentidadeVisualFugaTes.CarregarLogo();
        areaMarca.Paint += (_, e) =>
        {
            var dentro = new Rectangle(
                areaMarca.Padding.Left,
                areaMarca.Padding.Top,
                areaMarca.Width - areaMarca.Padding.Horizontal,
                areaMarca.Height - areaMarca.Padding.Vertical);

            if (logotipo is not null)
            {
                e.Graphics.InterpolationMode = System.Drawing.Drawing2D.InterpolationMode.HighQualityBicubic;
                var escala = Math.Min(dentro.Width / (float)logotipo.Width, dentro.Height / (float)logotipo.Height);
                var largura = (int)(logotipo.Width * escala);
                var altura = (int)(logotipo.Height * escala);
                e.Graphics.DrawImage(logotipo,
                    dentro.Left + (dentro.Width - largura) / 2,
                    dentro.Top + (dentro.Height - altura) / 2,
                    largura, altura);
            }
            else
            {
                IdentidadeVisualFugaTes.DesenharMarcaAproximada(e.Graphics, dentro);
            }
        };

        caixaUsuario.Controls.Add(iconeUsuario);
        caixaUsuario.Controls.Add(usuario);
        caixaSenha.Controls.Add(iconeSenha);
        caixaSenha.Controls.Add(senha);

        cartao.Controls.AddRange([areaMarca, titulo, subtitulo, rotuloUsuario, caixaUsuario,
            rotuloSenha, caixaSenha, mensagem, entrar, sair, rodape]);
        Controls.Add(cartao);
    }

    // ===================================================================== a estrutura do FugaPET
    //
    // TODOS OS NUMEROS DESTA TELA SAIRAM DE MEDICAO, pixel a pixel, da captura do FugaPET a
    // 1920x1080 - nenhum foi escolhido no olho. O que a medicao mostrou e que o FugaPET NAO e esta
    // tela ampliada:
    //
    //                        FugaTES (antes)   FugaPET
    //   cartao .............. 720 x 769        711 x 783
    //   margem interna ....... 53               31
    //   largura do conteudo . 614              649
    //   logotipo ............ 430 x 152        267 x  95     <- MENOR, 0,62x
    //   "Acesso ao Sistema" . 273px            410px         <- MAIOR, 1,50x
    //   subtitulo ........... 304px            423px
    //   rotulo "Usuario" ..... 58px             87px         <- 1,50x
    //   "Digite a senha" .... 121px            185px         <- 1,53x
    //   icone do campo ....... 16px             25px         <- 1,56x
    //   altura das caixas .... 55               60
    //   vao antes do Entrar .. 54              119
    //
    // Logo MENOR e texto MAIOR ao mesmo tempo: e o oposto de uma ampliacao uniforme, e foi por
    // isso que a escala unica que esta tela teve antes foi substituida por estes valores. Eles
    // moram todos aqui e em PosicionarCartao, cada um ao lado da medida que o originou.
    //
    // O QUE NAO VEIO DO FugaPET: as cores e os textos, que continuam os do FugaTES, como pedido.
    //
    // E por isso o rodape e o unico elemento que NAO bate em largura - 300px contra 224px. Ele diz
    // "FugaTES - Integracoes SAP / Guardian" onde o FugaPET diz "FugaPET - Integracao SAP". A
    // divergencia e o texto, nao o layout, e tentar fecha-la seria mexer justamente no que foi
    // mandado preservar.

    /// <summary>Fonte do cartao. Ninguem aqui cria Font sem passar por ela.</summary>
    /// <remarks>
    /// Os pontos ja sao os finais: o WinForms escala fonte em pontos junto com o DPI, entao
    /// multiplicar por fator aqui dobraria a conta numa estacao a 125%.
    /// </remarks>
    private static Font Fonte(float pontos, FontStyle estilo = FontStyle.Regular)
        => new("Segoe UI", pontos, estilo);

    private void AplicarEstilo()
    {
        titulo.Font = Fonte(36F, FontStyle.Bold);        // FugaPET: "Acesso ao Sistema" em 410px
        titulo.ForeColor = IdentidadeVisualFugaTes.Carvao;
        subtitulo.Font = Fonte(18.2F);                   // FugaPET: a frase inteira em 423px
        subtitulo.ForeColor = IdentidadeVisualFugaTes.TextoSecundario;

        foreach (var rotulo in new[] { rotuloUsuario, rotuloSenha })
        {
            rotulo.Font = Fonte(18F, FontStyle.Bold);    // FugaPET: "Usuario" em 87px
            rotulo.ForeColor = IdentidadeVisualFugaTes.Carvao;
        }

        foreach (var caixa in new[] { caixaUsuario, caixaSenha })
        {
            caixa.BackColor = IdentidadeVisualFugaTes.FundoCampo;
            caixa.Padding = new Padding(1);
            caixa.Paint += (remetente, e) =>
            {
                var alvo = (Panel)remetente!;
                var foco = alvo == caixaUsuario ? usuario.Focused : senha.Focused;
                using var caneta = new Pen(foco ? IdentidadeVisualFugaTes.Ambar : IdentidadeVisualFugaTes.BordaCampo, foco ? 2 : 1);
                e.Graphics.DrawRectangle(caneta, 0, 0, alvo.Width - 1, alvo.Height - 1);
            };
        }

        foreach (var icone in new[] { iconeUsuario, iconeSenha })
        {
            icone.Font = new Font("Segoe MDL2 Assets", 22F);  // FugaPET: icone em 25px
            icone.ForeColor = IdentidadeVisualFugaTes.TextoSecundario;
            icone.BackColor = Color.Transparent;
        }

        foreach (var campo in new[] { usuario, senha })
        {
            campo.Font = Fonte(22F);                     // FugaPET: "Digite a senha" em 185px
            campo.BackColor = IdentidadeVisualFugaTes.FundoCampo;
            campo.ForeColor = IdentidadeVisualFugaTes.Carvao;
            campo.GotFocus += (_, _) => { caixaUsuario.Invalidate(); caixaSenha.Invalidate(); };
            campo.LostFocus += (_, _) => { caixaUsuario.Invalidate(); caixaSenha.Invalidate(); };
        }

        mensagem.Font = Fonte(13F, FontStyle.Bold);
        mensagem.ForeColor = IdentidadeVisualFugaTes.VerdeEscuro;

        entrar.BackColor = IdentidadeVisualFugaTes.Verde;
        entrar.ForeColor = Color.White;
        entrar.Font = Fonte(20F, FontStyle.Bold);
        entrar.FlatAppearance.BorderSize = 0;
        entrar.FlatAppearance.MouseOverBackColor = IdentidadeVisualFugaTes.VerdeEscuro;

        sair.BackColor = Color.White;
        sair.ForeColor = IdentidadeVisualFugaTes.Carvao;
        sair.Font = Fonte(20F, FontStyle.Bold);
        sair.FlatAppearance.BorderSize = 1;
        sair.FlatAppearance.BorderColor = IdentidadeVisualFugaTes.BordaCampo;

        rodape.Font = Fonte(13.5F);
        rodape.ForeColor = IdentidadeVisualFugaTes.TextoSecundario;
    }

    /// <summary>Largura do texto mais largo do cartao, na fonte que cada rotulo tem agora.</summary>
    private int LarguraDoTextoMaisLargo()
    {
        var textos = new (string Texto, Font Fonte)[]
        {
            (titulo.Text, titulo.Font),
            (subtitulo.Text, subtitulo.Font),
            (rodape.Text, rodape.Font),
            ("Usuário ou senha inválidos.", mensagem.Font),
            ("Não foi possível consultar os usuários: NpgsqlException", mensagem.Font)
        };

        var maior = 0;
        foreach (var (texto, fonte) in textos)
            maior = Math.Max(maior, TextRenderer.MeasureText(texto, fonte).Width);
        return maior;
    }

    private void PosicionarCartao()
    {
        // O fator agora e SO o do DPI. A escala unica que havia aqui antes multiplicava o fator e
        // as fontes juntas; com os valores do FugaPET isso deixou de fazer sentido, porque o logo
        // dele e menor enquanto o texto e maior - nao ha um numero que faca as duas coisas.
        var fator = DeviceDpi / 96f;

        // Um pixel da captura do FugaPET, ajustado ao DPI desta estacao.
        int P(float px) => Arredondar(px * fator);

        int margem = P(31);                                      // FugaPET: 31
        int largura = Math.Max(P(649), LarguraDoTextoMaisLargo());// FugaPET: 649
        int larguraCartao = largura + margem * 2;                 // da 711, o do FugaPET

        // O Math.Max acima existe porque os textos daqui sao MAIORES que os de la: o rodape diz
        // "Integracoes SAP / Guardian" onde o FugaPET diz "Integracao SAP". Se algum dia um texto
        // passar de 649, o cartao cresce em vez de cortar a frase - imitar uma medida ao preco de
        // esconder conteudo seria trocar um defeito visivel por um pior.

        // POSICOES ABSOLUTAS, em pixels a partir do topo do cartao (y=148 na captura do FugaPET).
        //
        // Absolutas, e nao acumuladas: com vao somado, qualquer fonte que renderize um pixel mais
        // alta empurra tudo o que vem depois e o fim do cartao sai do lugar. Como aqui o que tem
        // de bater e a ESTRUTURA inteira contra uma referencia medida, cada faixa vai direto para
        // a coordenada em que ela esta la.
        //
        // OS NUMEROS NAO SAO OS DA MEDICAO, e isso e deliberado. A medicao ve TINTA; o que se
        // define aqui e o TOPO DA FAIXA, e um Label desenha a primeira linha alguns pixels abaixo
        // do topo por causa da entrelinha interna da fonte. Por isso os rotulos ficam ~4px acima
        // do alvo: e o deslocamento que FAZ a tinta cair onde ela esta no FugaPET. O comentario de
        // cada linha diz onde a tinta tem de aparecer, que e o que se confere depois.
        //
        // Conferido rendendo esta tela e medindo o PNG com o MESMO analisador usado na captura do
        // FugaPET - cartao, titulo, as duas caixas e o Sair saem identicos; logo e subtitulo ficam
        // a 1px, e os rotulos a 2px de altura, que e antialiasing do acento.
        void Por(Control c, float topo, float altura)
        {
            c.Left = margem;
            c.Width = largura;
            c.Top = P(topo);

            // A FAIXA NUNCA FICA MENOR DO QUE O TEXTO PRECISA, e este Math.Max nao e zelo: na
            // primeira versao destes valores o titulo de 36pt recebeu uma faixa de 46px e saiu
            // CORTADO na tela. Pior, a conferencia por pixels nao viu - ela mede a tinta
            // desenhada, e tinta que faltou nao aparece em captura nenhuma. Quem acusou foi a
            // comparacao entre PreferredSize e Size, que e a unica que enxerga corte.
            //
            // Aqui a estacao e que decide: DPI, versao da fonte e preferencias de renderizacao
            // mudam a altura de linha, e um valor fixo que cabe nesta maquina pode nao caber na
            // de outra. Perder 2px de fidelidade e muito melhor do que cortar o texto.
            c.Height = Math.Max(P(altura), c.PreferredSize.Height);
        }

        // O logotipo guarda a PROPORCAO dele, para nunca aparecer esticado. A largura e a do
        // FugaPET - 267 de 649 de conteudo, ou 41% -, bem menor que os 70% que esta tela usava.
        // Foi a medicao que apontou isso, e e a mudanca mais contraintuitiva do conjunto: o
        // FugaPET tem logo MENOR e texto MAIOR.
        var proporcaoLogo = logotipo is not null ? logotipo.Height / (float)logotipo.Width : 0.36f;
        areaMarca.Padding = Padding.Empty;
        areaMarca.Left = margem;
        areaMarca.Width = largura;
        areaMarca.Height = Math.Max(1, Arredondar(largura * 0.411f * proporcaoLogo));
        areaMarca.Top = P(37);                                   // FugaPET: tinta em 185 - 148 = 37

        Por(titulo,        151, 74);                             // FugaPET: tinta em 169
        Por(subtitulo,     223, 40);                             // FugaPET: tinta em 232
        Por(rotuloUsuario, 272, 38);                             // FugaPET: tinta em 280
        CaixaEm(caixaUsuario, iconeUsuario, usuario, margem, largura, P(310), P(60), fator);
        Por(rotuloSenha,   386, 38);                             // FugaPET: tinta em 394
        CaixaEm(caixaSenha,   iconeSenha,   senha,   margem, largura, P(424), P(60), fator);

        // O vao de 119px entre a caixa da senha e o Entrar e do FugaPET, e nao sobra de layout. E
        // nele que a mensagem de erro aparece, sem empurrar os botoes quando surge: o lugar dela
        // ja esta reservado, e por isso a tela nao "pula" ao recusar uma senha.
        Por(mensagem,      492, 34);
        Por(entrar,        601, 58);                             // FugaPET: tinta em 602, altura 56
        Por(sair,          668, 52);                             // FugaPET: tinta em 668, altura 52
        Por(rodape,        733, 30);                             // FugaPET: tinta em 741

        cartao.Size = new Size(larguraCartao, P(783));           // FugaPET: 930 - 148 + 1 = 783
        cartao.Left = Math.Max(0, (ClientSize.Width - cartao.Width) / 2);
        cartao.Top = Math.Max(0, (ClientSize.Height - cartao.Height) / 2);
    }

    private static void CaixaEm(Panel caixa, Label icone, TextBox campo, int margem, int largura,
        int topo, int altura, float fator)
    {
        caixa.Left = margem;
        caixa.Width = largura;
        caixa.Height = altura;
        caixa.Top = topo;

        // No FugaPET o icone mede 25px e comeca 15px depois da borda da caixa, e o texto do campo
        // comeca em 57px. O quadro do icone e maior que o glifo, entao 10 + 44 + 2 poe o texto em
        // 56 - um pixel do alvo.
        int lado = Arredondar(44 * fator);
        icone.SetBounds(Arredondar(10 * fator), 0, lado, altura);
        campo.SetBounds(icone.Right + Arredondar(2 * fator),
            (altura - campo.PreferredSize.Height) / 2,
            largura - icone.Right - Arredondar(14 * fator),
            campo.PreferredSize.Height);
    }

    private static int Arredondar(float valor) => (int)Math.Round(valor, MidpointRounding.AwayFromZero);

    private async Task TentarEntrarAsync()
    {
        if (autenticador is null)
        {
            mensagem.ForeColor = IdentidadeVisualFugaTes.VerdeEscuro;
            mensagem.Text = "Consulta de usuários indisponível nesta estação.";
            return;
        }

        entrar.Enabled = false;
        mensagem.Text = "Verificando...";
        try
        {
            var resultado = await autenticador.AutenticarAsync(usuario.Text, senha.Text);
            if (!resultado.Sucesso)
            {
                mensagem.Text = resultado.Mensagem;
                senha.Clear();
                senha.Focus();
                return;
            }

            UsuarioAutenticado = resultado.NomeUsuario ?? usuario.Text;
            PerfilAutenticado = resultado.Perfil ?? string.Empty;
            DialogResult = DialogResult.OK;
            Close();
        }
        finally
        {
            if (!IsDisposed) entrar.Enabled = true;
        }
    }
}
