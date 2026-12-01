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
        Font = Fonte(10F);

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

    /// <summary>
    /// O quanto o cartao e maior do que o desenho original, para se aproximar do FugaPET.
    /// </summary>
    /// <remarks>
    /// MEDIDO NAS DUAS TELAS, a 1920x1080, e nao escolhido no olho:
    ///   cartao .. 600px no FugaTES contra 712px no FugaPET ... 1,19x
    ///   titulo .. "Acesso ao Sistema" em 237px contra 412px .. 1,74x
    ///   rotulo .. "Usuario" em 54px contra 98px ............... 1,81x
    ///
    /// Ou seja, o FugaPET NAO e este cartao ampliado: e um cartao pouco maior com tipografia bem
    /// mais pesada, e portanto com respiro proporcionalmente menor. Copiar os dois numeros
    /// separados mudaria o desenho, e nao o tamanho dele.
    ///
    /// Esta escala e UMA SO, aplicada a geometria e as fontes juntas, de modo que as proporcoes
    /// do FugaTES continuem as mesmas e so o conjunto cresca. 1,20 poe o cartao nos ~720px do
    /// FugaPET. Quem quiser a tipografia pesada dele mexe AQUI, num numero so, e tudo acompanha -
    /// era para evitar catorze constantes fora de sincronia que ela existe.
    ///
    /// Ela multiplica o fator de DPI, e nao o substitui: numa estacao a 125% as duas coisas se
    /// somam, como devem.
    /// </remarks>
    private const float EscalaCartao = 1.20f;

    /// <summary>Fonte do cartao, ja na escala. Ninguem aqui cria Font sem passar por ela.</summary>
    private static Font Fonte(float pontos, FontStyle estilo = FontStyle.Regular)
        => new("Segoe UI", pontos * EscalaCartao, estilo);

    private void AplicarEstilo()
    {
        titulo.Font = Fonte(20F, FontStyle.Bold);
        titulo.ForeColor = IdentidadeVisualFugaTes.Carvao;
        subtitulo.Font = Fonte(10.5F);
        subtitulo.ForeColor = IdentidadeVisualFugaTes.TextoSecundario;

        foreach (var rotulo in new[] { rotuloUsuario, rotuloSenha })
        {
            rotulo.Font = Fonte(10F, FontStyle.Bold);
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
            icone.Font = new Font("Segoe MDL2 Assets", 12F * EscalaCartao);
            icone.ForeColor = IdentidadeVisualFugaTes.TextoSecundario;
            icone.BackColor = Color.Transparent;
        }

        foreach (var campo in new[] { usuario, senha })
        {
            campo.Font = Fonte(12F);
            campo.BackColor = IdentidadeVisualFugaTes.FundoCampo;
            campo.ForeColor = IdentidadeVisualFugaTes.Carvao;
            campo.GotFocus += (_, _) => { caixaUsuario.Invalidate(); caixaSenha.Invalidate(); };
            campo.LostFocus += (_, _) => { caixaUsuario.Invalidate(); caixaSenha.Invalidate(); };
        }

        mensagem.Font = Fonte(9.5F, FontStyle.Bold);
        mensagem.ForeColor = IdentidadeVisualFugaTes.VerdeEscuro;

        entrar.BackColor = IdentidadeVisualFugaTes.Verde;
        entrar.ForeColor = Color.White;
        entrar.Font = Fonte(11F, FontStyle.Bold);
        entrar.FlatAppearance.BorderSize = 0;
        entrar.FlatAppearance.MouseOverBackColor = IdentidadeVisualFugaTes.VerdeEscuro;

        sair.BackColor = Color.White;
        sair.ForeColor = IdentidadeVisualFugaTes.Carvao;
        sair.Font = Fonte(11F, FontStyle.Bold);
        sair.FlatAppearance.BorderSize = 1;
        sair.FlatAppearance.BorderColor = IdentidadeVisualFugaTes.BordaCampo;

        rodape.Font = Fonte(9F);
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
        // A escala do cartao multiplica o fator de DPI, e nao o substitui: numa estacao a 125% as
        // duas coisas se somam. As fontes passam pela mesma escala, em Fonte().
        var fator = DeviceDpi / 96f * EscalaCartao;
        int margem = Arredondar(44 * fator);
        int largura = Math.Max(Arredondar(512 * fator), LarguraDoTextoMaisLargo());
        int larguraCartao = largura + margem * 2;

        int y = Arredondar(32 * fator);

        void Faixa(Control c, int alturaMinima, int espaco)
        {
            c.Left = margem;
            c.Width = largura;
            c.Height = Math.Max(Arredondar(alturaMinima * fator), c.PreferredSize.Height);
            c.Top = y;
            y = c.Bottom + Arredondar(espaco * fator);
        }

        // Logo no topo do cartao, limpo e centralizado, como no FugaPET: sem moldura e sem caixa
        // colorida. A altura sai da PROPORCAO do logotipo, para ele nunca aparecer esticado; os 70%
        // de largura deixam respiro nas laterais em vez de encostar nas bordas do cartao.
        var proporcaoLogo = logotipo is not null ? logotipo.Height / (float)logotipo.Width : 0.36f;
        areaMarca.Padding = Padding.Empty;
        areaMarca.Left = margem;
        areaMarca.Width = largura;
        areaMarca.Height = Math.Max(1, Arredondar(largura * 0.70f * proporcaoLogo));
        areaMarca.Top = y;
        y = areaMarca.Bottom + Arredondar(22 * fator);

        Faixa(titulo, 42, 4);
        Faixa(subtitulo, 26, 20);
        Faixa(rotuloUsuario, 22, 4);
        FaixaCampo(caixaUsuario, iconeUsuario, usuario, margem, largura, ref y, fator, 16);
        Faixa(rotuloSenha, 22, 4);
        FaixaCampo(caixaSenha, iconeSenha, senha, margem, largura, ref y, fator, 12);
        Faixa(mensagem, 22, 10);
        Faixa(entrar, 48, 10);
        Faixa(sair, 44, 14);
        Faixa(rodape, 22, 0);

        cartao.Size = new Size(larguraCartao, y + Arredondar(28 * fator));
        cartao.Left = Math.Max(0, (ClientSize.Width - cartao.Width) / 2);
        cartao.Top = Math.Max(0, (ClientSize.Height - cartao.Height) / 2);
    }

    private static void FaixaCampo(Panel caixa, Label icone, TextBox campo, int margem, int largura,
        ref int y, float fator, int espaco)
    {
        int altura = Math.Max(Arredondar(46 * fator), campo.PreferredSize.Height + Arredondar(16 * fator));
        caixa.Left = margem;
        caixa.Width = largura;
        caixa.Height = altura;
        caixa.Top = y;

        int lado = Arredondar(34 * fator);
        icone.SetBounds(Arredondar(6 * fator), 0, lado, altura);
        campo.SetBounds(icone.Right + Arredondar(2 * fator),
            (altura - campo.PreferredSize.Height) / 2,
            largura - icone.Right - Arredondar(14 * fator),
            campo.PreferredSize.Height);

        y = caixa.Bottom + Arredondar(espaco * fator);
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
            DialogResult = DialogResult.OK;
            Close();
        }
        finally
        {
            if (!IsDisposed) entrar.Enabled = true;
        }
    }
}
