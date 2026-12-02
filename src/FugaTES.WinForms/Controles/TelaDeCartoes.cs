namespace FugaTES.WinForms.Controles;

/// <summary>
/// A parte da tela de cartoes que o painel precisa enxergar sem saber de qual menu ela e.
/// </summary>
/// <remarks>
/// Existe por causa do ProcessCmdKey do painel: ele encaminha F1..F9 para a tela que estiver na
/// area de conteudo, e com <see cref="TelaDeCartoes{T}"/> sendo generica ele teria de testar um
/// tipo fechado por menu - um "is TelaDeCartoes&lt;ModuloFugaTes&gt;" e outro
/// "is TelaDeCartoes&lt;CategoriaMasterdataR3&gt;" -, e esqueceria o terceiro menu no dia em que
/// houver um.
/// </remarks>
internal abstract class TelaDeCartoes : UserControl
{
    /// <summary>Abre o cartao do atalho, se houver um. Falso quando a tecla nao e de nenhum.</summary>
    internal abstract bool TentarAtalho(Keys tecla);
}

/// <summary>Um cartao do menu: o que ele mostra e o que ele abre.</summary>
/// <param name="Chave">O que o evento devolve ao painel - o enum do menu.</param>
/// <param name="Icone">Glifo de Segoe MDL2 Assets. Conferido numa tira renderizada, nao adivinhado.</param>
/// <param name="Cor">Uma das cores da marca; tinge o icone, o quadro dele e a seta.</param>
/// <param name="Disponivel">
/// Falso quando o cartao nao abre AGORA (sessao de demonstracao, por exemplo). O selo diz isso
/// antes do clique, e o atalho some junto: sem destino nao ha o que a tecla abra.
/// </param>
internal sealed record CartaoDoMenu<T>(
    T Chave, string Titulo, string Descricao, char Icone, Color Cor, Keys Atalho, bool Disponivel);

/// <summary>
/// Um menu em cartoes, dentro da area de conteudo do painel - o molde da tela de Cadastros do
/// FugaPET, com as nossas cores e os nossos textos.
/// </summary>
/// <remarks>
/// <para>
/// E UM UserControl, e nao uma janela: no FugaPET esses menus vivem DENTRO do painel - a lateral e
/// o cabecalho continuam a vista e so a area de conteudo troca. Ate 01/12/2026 os nossos abriam
/// como caixa de dialogo por cima, com os botoes empilhados.
/// </para>
/// <para>
/// AS MEDIDAS SAO AS DO FugaPET, lidas do CadastroForm.Designer.cs dele e nao estimadas de uma
/// captura: cartao de 240x250 com margem de 20, quadro de icone de 56x56 em (82,20), titulo em
/// (20,92), descricao em (20,156), selo e atalho em y=214, seta em (190,207), fileira em (28,70)
/// e titulo de secao em (28,24).
/// </para>
/// <para>
/// O CLIQUE E LIGADO EM CADA FILHO, e nao so no cartao: Label e Panel nao deixam o clique subir
/// para o pai no WinForms, e um cartao que responde no icone e fica mudo no titulo parece
/// defeito, e nao desenho.
/// </para>
/// </remarks>
internal sealed class TelaDeCartoes<T> : TelaDeCartoes where T : notnull
{
    /// <summary>Qual cartao foi escolhido. Quem abre o destino e o painel, que ja sabe como.</summary>
    internal event EventHandler<T>? CartaoEscolhido;

    private readonly Dictionary<Keys, T> atalhos = new();

    internal TelaDeCartoes(string titulo, IEnumerable<CartaoDoMenu<T>> cartoes)
    {
        Dock = DockStyle.Fill;
        BackColor = IdentidadeVisualFugaTes.FundoCampo;
        Padding = new Padding(28, 24, 28, 24);

        var rotulo = new Label
        {
            AutoSize = false,
            BackColor = Color.Transparent,
            Font = new Font("Segoe UI", 14F, FontStyle.Bold),
            ForeColor = IdentidadeVisualFugaTes.Carvao,
            Location = new Point(28, 24),
            Size = new Size(380, 28),
            Text = titulo,
            TextAlign = ContentAlignment.MiddleLeft,
        };

        var fileira = new FlowLayoutPanel
        {
            AutoScroll = true,
            BackColor = Color.Transparent,
            Location = new Point(28, 70),
            Padding = new Padding(0, 0, 8, 8),
        };

        Controls.Add(fileira);
        Controls.Add(rotulo);

        // A FILEIRA ACOMPANHA O TAMANHO DA AREA, e nao fica no tamanho do projeto: a area de
        // conteudo muda de largura com a janela, e uma fileira fixa esconderia o ultimo cartao
        // numa tela menor em vez de quebra-lo para a linha de baixo.
        void AjustarFileira() => fileira.Size = new Size(
            Math.Max(260, ClientSize.Width - 56),
            Math.Max(200, ClientSize.Height - 94));
        Resize += (_, _) => AjustarFileira();
        AjustarFileira();

        foreach (var cartao in cartoes)
        {
            if (cartao.Disponivel) atalhos[cartao.Atalho] = cartao.Chave;
            fileira.Controls.Add(Montar(cartao));
        }
    }

    /// <summary>
    /// F1, F2, F3... abrem os cartoes, como no FugaPET - e e por isso que o selo do atalho aparece.
    /// </summary>
    /// <remarks>
    /// Quem chama e o painel, do ProcessCmdKey dele: embutido na area de conteudo, este controle
    /// so receberia a tecla se o foco estivesse dentro dele, e normalmente ele esta no menu
    /// lateral. Um atalho escrito no cartao que so funciona as vezes e pior que nenhum.
    /// </remarks>
    internal override bool TentarAtalho(Keys tecla)
    {
        if (!atalhos.TryGetValue(tecla, out var chave)) return false;
        CartaoEscolhido?.Invoke(this, chave);
        return true;
    }

    private PainelArredondado Montar(CartaoDoMenu<T> cartao)
    {
        var corpo = new PainelArredondado
        {
            CorDaBorda = IdentidadeVisualFugaTes.BordaCampo,
            CorDoFundo = Color.White,
            Cursor = Cursors.Hand,
            Margin = new Padding(0, 0, 20, 20),
            Size = new Size(240, 250),
            Name = "cartao" + cartao.Chave,
        };

        var quadro = new PainelArredondado
        {
            CorDoFundo = IdentidadeVisualFugaTes.Clarear(cartao.Cor, 0.82f),
            EspessuraDaBorda = 0,
            RaioDoCanto = 9,
            Cursor = Cursors.Hand,
            Location = new Point(82, 20),
            Size = new Size(56, 56),
        };
        quadro.Controls.Add(new Label
        {
            BackColor = Color.Transparent,
            Cursor = Cursors.Hand,
            Dock = DockStyle.Fill,
            Font = new Font("Segoe MDL2 Assets", 22F),
            ForeColor = cartao.Cor,
            Text = cartao.Icone.ToString(),
            TextAlign = ContentAlignment.MiddleCenter,
        });

        corpo.Controls.Add(quadro);
        corpo.Controls.Add(Texto(cartao.Titulo, new Font("Segoe UI", 14F, FontStyle.Bold),
            IdentidadeVisualFugaTes.Carvao, new Point(20, 92), new Size(185, 62)));
        corpo.Controls.Add(Texto(cartao.Descricao, new Font("Segoe UI", 9.25F),
            IdentidadeVisualFugaTes.TextoSecundario, new Point(20, 156), new Size(175, 46)));

        // O SELO DIZ O ESTADO DE AGORA, e nao "Disponivel" fixo como no molde: em sessao de
        // demonstracao parte dos destinos nao tem leitura, e anunciar disponibilidade que o clique
        // vai desmentir e pior do que nao ter selo.
        var selo = Texto(cartao.Disponivel ? "Disponível" : "Indisponível",
            new Font("Segoe UI", 8.5F, FontStyle.Bold),
            cartao.Disponivel ? IdentidadeVisualFugaTes.VerdeEscuro : IdentidadeVisualFugaTes.TextoSecundario,
            new Point(20, 214), new Size(92, 28));
        selo.BackColor = cartao.Disponivel
            ? IdentidadeVisualFugaTes.Clarear(IdentidadeVisualFugaTes.Verde, 0.78f)
            : IdentidadeVisualFugaTes.FundoCampo;
        corpo.Controls.Add(selo);

        var tecla = Texto(cartao.Atalho.ToString(), new Font("Segoe UI", 8.5F, FontStyle.Bold),
            IdentidadeVisualFugaTes.TextoSecundario, new Point(120, 214), new Size(38, 28));
        tecla.BackColor = IdentidadeVisualFugaTes.Clarear(IdentidadeVisualFugaTes.TextoSecundario, 0.88f);
        tecla.Visible = cartao.Disponivel;   // sem destino nao ha atalho, e o cartao nao promete um
        corpo.Controls.Add(tecla);

        corpo.Controls.Add(Texto("→", new Font("Segoe UI", 21F), cartao.Cor,
            new Point(190, 207), new Size(32, 36)));

        foreach (var alvo in Todos(corpo))
            alvo.Click += (_, _) => CartaoEscolhido?.Invoke(this, cartao.Chave);

        return corpo;
    }

    private static Label Texto(string texto, Font fonte, Color cor, Point onde, Size tamanho) => new()
    {
        AutoSize = false,
        BackColor = Color.Transparent,
        Cursor = Cursors.Hand,
        Font = fonte,
        ForeColor = cor,
        Location = onde,
        Size = tamanho,
        Text = texto,
        TextAlign = ContentAlignment.MiddleCenter,
    };

    private static IEnumerable<Control> Todos(Control raiz)
    {
        yield return raiz;
        foreach (Control filho in raiz.Controls)
            foreach (var neto in Todos(filho))
                yield return neto;
    }
}
