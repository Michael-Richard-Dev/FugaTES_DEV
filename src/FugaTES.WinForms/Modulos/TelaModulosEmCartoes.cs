using FugaTES.Aplicacao.Consultas.Seguranca;
using FugaTES.WinForms.Controles;

namespace FugaTES.WinForms.Modulos;

/// <summary>
/// Os modulos do FugaTES em cartoes, dentro da area de conteudo do painel.
/// </summary>
/// <remarks>
/// <para>
/// E UM UserControl, e nao uma janela: no FugaPET a tela de modulos vive DENTRO do painel - a
/// lateral e o cabecalho continuam a vista e so a area de conteudo troca. Ate 01/12/2026 a nossa
/// abria como caixa de dialogo por cima, com tres botoes empilhados; o operador pediu o padrao de
/// la, e o cartao sem a moldura de janela e o que faz a diferenca.
/// </para>
/// <para>
/// AS MEDIDAS SAO AS DO FugaPET, lidas do CadastroForm.Designer.cs dele: cartao de 240x250 com
/// margem de 20, quadro de icone de 56x56 em (82,20), titulo em (20,92), descricao em (20,156),
/// selo e atalho em y=214 e a seta em (190,207). O que muda sao as CORES e os TEXTOS, que sao
/// nossos - foi exatamente o que o operador pediu.
/// </para>
/// <para>
/// O CLIQUE E LIGADO EM CADA FILHO, e nao so no cartao: Label e Panel nao deixam o clique subir
/// para o pai no WinForms, entao clicar no titulo ou no selo nao faria nada - e um cartao que
/// responde em uma metade e fica mudo na outra parece defeito, e nao desenho.
/// </para>
/// </remarks>
public sealed class TelaModulosEmCartoes : UserControl
{
    /// <summary>Qual cartao foi escolhido. Quem abre o destino e o painel, que ja sabe como.</summary>
    public event EventHandler<ModuloFugaTes>? ModuloEscolhido;

    // OS ICONES SAO DA FONTE DO PROPRIO WINDOWS (Segoe MDL2 Assets), como os do menu lateral: nao
    // trazem arquivo novo para distribuir. Ficam ESCAPADOS e com nome porque o caractere cru e da
    // area de uso privado do Unicode - no editor e no diff ele aparece como um quadrado, e um dia
    // alguem o "corrigiria". O desenho de cada um foi conferido numa tira renderizada antes de
    // escolher: documento para o ACM, sacola para o MM, setas de ida e volta para o SD.
    private const char IconeAcm = '\uE7C3';
    private const char IconeMm = '\uE719';
    private const char IconeSd = '\uE8AB';

    private readonly Dictionary<Keys, ModuloFugaTes> atalhos = new();

    /// <param name="areas">O que o perfil de quem entrou alcanca; o resto nem e criado.</param>
    /// <param name="disponivel">
    /// Se o modulo abre AGORA. Falso em sessao de demonstracao, onde MM e SD nao tem leitura - e o
    /// selo do cartao diz isso antes do clique, em vez de a tela avisar depois.
    /// </param>
    public TelaModulosEmCartoes(AreaAcesso areas, Func<ModuloFugaTes, bool> disponivel)
    {
        Dock = DockStyle.Fill;
        BackColor = IdentidadeVisualFugaTes.FundoCampo;
        Padding = new Padding(28, 24, 28, 24);

        var titulo = new Label
        {
            AutoSize = false,
            BackColor = Color.Transparent,
            Font = new Font("Segoe UI", 14F, FontStyle.Bold),
            ForeColor = IdentidadeVisualFugaTes.Carvao,
            Location = new Point(28, 24),
            Size = new Size(380, 28),
            Text = "Módulos do FugaTES",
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
        Controls.Add(titulo);

        // A FILEIRA ACOMPANHA O TAMANHO DA AREA, e nao fica no tamanho do projeto: a area de
        // conteudo muda de largura com a janela, e uma fileira fixa esconderia o terceiro cartao
        // numa tela menor em vez de quebra-lo para a linha de baixo.
        void AjustarFileira() => fileira.Size = new Size(
            Math.Max(260, ClientSize.Width - 56),
            Math.Max(200, ClientSize.Height - 94));
        Resize += (_, _) => AjustarFileira();
        AjustarFileira();

        // A ORDEM E A DO MENU ANTIGO: ACM, MM, SD. Quem ja usava a tela procura o cartao no lugar
        // onde o botao estava.
        if ((areas & AreaAcesso.ModuloAcm) != 0)
            fileira.Controls.Add(Cartao(ModuloFugaTes.Acm, "ACM", "Contratos e protocolos do ACM.",
                IconeAcm, IdentidadeVisualFugaTes.Verde, Keys.F1, disponivel(ModuloFugaTes.Acm)));

        if ((areas & AreaAcesso.ModuloMm) != 0)
            fileira.Controls.Add(Cartao(ModuloFugaTes.Mm, "MM", "Pedidos de compra lidos do SAP.",
                IconeMm, IdentidadeVisualFugaTes.Ambar, Keys.F2, disponivel(ModuloFugaTes.Mm)));

        if ((areas & AreaAcesso.ModuloSd) != 0)
            fileira.Controls.Add(Cartao(ModuloFugaTes.Sd, "SD", "Ordens de venda e devolutivas.",
                IconeSd, IdentidadeVisualFugaTes.VerdeEscuro, Keys.F3, disponivel(ModuloFugaTes.Sd)));
    }

    /// <summary>
    /// F1, F2 e F3 abrem os cartoes, como no FugaPET - e e por isso que o selo do atalho aparece.
    /// </summary>
    /// <remarks>
    /// Quem chama e o painel, do ProcessCmdKey dele: embutido na area de conteudo, este controle
    /// so receberia a tecla se o foco estivesse dentro dele, e normalmente ele esta no menu
    /// lateral. Um atalho escrito no cartao que so funciona as vezes e pior que nenhum.
    /// </remarks>
    public bool TentarAtalho(Keys tecla)
    {
        if (!atalhos.TryGetValue(tecla, out var modulo)) return false;
        ModuloEscolhido?.Invoke(this, modulo);
        return true;
    }

    private PainelArredondado Cartao(ModuloFugaTes modulo, string titulo, string descricao,
        char icone, Color cor, Keys atalho, bool disponivel)
    {
        if (disponivel) atalhos[atalho] = modulo;

        var cartao = new PainelArredondado
        {
            CorDaBorda = IdentidadeVisualFugaTes.BordaCampo,
            CorDoFundo = Color.White,
            Cursor = Cursors.Hand,
            Margin = new Padding(0, 0, 20, 20),
            Size = new Size(240, 250),
            Name = "cartao" + modulo,
        };

        var quadro = new PainelArredondado
        {
            CorDoFundo = IdentidadeVisualFugaTes.Clarear(cor, 0.82f),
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
            ForeColor = cor,
            Text = icone.ToString(),
            TextAlign = ContentAlignment.MiddleCenter,
        });

        cartao.Controls.Add(quadro);
        cartao.Controls.Add(Texto(titulo, new Font("Segoe UI", 14F, FontStyle.Bold),
            IdentidadeVisualFugaTes.Carvao, new Point(20, 92), new Size(185, 62)));
        cartao.Controls.Add(Texto(descricao, new Font("Segoe UI", 9.25F),
            IdentidadeVisualFugaTes.TextoSecundario, new Point(20, 156), new Size(175, 46)));

        // O SELO DIZ O ESTADO DE AGORA, e nao "Disponivel" fixo como no molde: em sessao de
        // demonstracao o MM e o SD nao tem leitura, e anunciar disponibilidade que o clique vai
        // desmentir e pior do que nao ter selo.
        var selo = Texto(disponivel ? "Disponível" : "Indisponível",
            new Font("Segoe UI", 8.5F, FontStyle.Bold),
            disponivel ? IdentidadeVisualFugaTes.VerdeEscuro : IdentidadeVisualFugaTes.TextoSecundario,
            new Point(20, 214), new Size(92, 28));
        selo.BackColor = disponivel
            ? IdentidadeVisualFugaTes.Clarear(IdentidadeVisualFugaTes.Verde, 0.78f)
            : IdentidadeVisualFugaTes.FundoCampo;
        cartao.Controls.Add(selo);

        var tecla = Texto(atalho.ToString(), new Font("Segoe UI", 8.5F, FontStyle.Bold),
            IdentidadeVisualFugaTes.TextoSecundario, new Point(120, 214), new Size(38, 28));
        tecla.BackColor = IdentidadeVisualFugaTes.Clarear(IdentidadeVisualFugaTes.TextoSecundario, 0.88f);
        tecla.Visible = disponivel;   // sem destino nao ha atalho, e o cartao nao deve prometer um
        cartao.Controls.Add(tecla);

        cartao.Controls.Add(Texto("→", new Font("Segoe UI", 21F), cor,
            new Point(190, 207), new Size(32, 36)));

        foreach (var alvo in Todos(cartao))
            alvo.Click += (_, _) => ModuloEscolhido?.Invoke(this, modulo);

        return cartao;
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
