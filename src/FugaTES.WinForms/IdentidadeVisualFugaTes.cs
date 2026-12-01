using System.Drawing.Drawing2D;

namespace FugaTES.WinForms;

/// <summary>
/// Cores, fundo e marca do FugaTES, tirados do logotipo FUGA S/A — Energias Renovaveis.
/// <para>
/// Fica num lugar so para a tela de login e o que vier depois usarem os mesmos valores. As telas
/// irmas (FugaPET, laranja; FugaAgro, verde escuro) seguem o mesmo desenho: fundo da marca com
/// efeito bisado, cartao branco centralizado, logo no topo do cartao.
/// </para>
/// </summary>
internal static class IdentidadeVisualFugaTes
{
    /// <summary>Verde oliva do logotipo.</summary>
    internal static readonly Color Verde = Color.FromArgb(0x86, 0x9A, 0x5F);

    /// <summary>Verde escurecido: borda do bisel e estado pressionado.</summary>
    internal static readonly Color VerdeEscuro = Color.FromArgb(0x3F, 0x4B, 0x2B);

    /// <summary>Ambar do logotipo. A SEGUNDA cor da marca, nao um detalhe.</summary>
    internal static readonly Color Ambar = Color.FromArgb(0xE8, 0xA3, 0x3C);

    /// <summary>Ambar escurecido, para o nucleo quente do bisel nao estourar.</summary>
    internal static readonly Color AmbarProfundo = Color.FromArgb(0xB4, 0x7B, 0x2A);

    /// <summary>Cinza-carvao do texto do logotipo.</summary>
    internal static readonly Color Carvao = Color.FromArgb(0x3C, 0x3C, 0x3B);

    internal static readonly Color TextoSecundario = Color.FromArgb(0x62, 0x6C, 0x7C);
    internal static readonly Color BordaCampo = Color.FromArgb(0xD5, 0xDA, 0xE1);
    internal static readonly Color FundoCampo = Color.FromArgb(0xF7, 0xF9, 0xFB);

    /// <summary>Arquivo do logotipo, relativo a pasta do executavel.</summary>
    internal const string CaminhoLogo = @"Recursos\fuga-energias-renovaveis.png";

    /// <summary>
    /// Logo da marca, ou null quando o arquivo ainda nao foi distribuido.
    /// <para>
    /// Devolver null e proposital: a tela desenha a marca no lugar. Uma tela de login sem marca e
    /// feia; uma tela de login que nao abre por falta de uma imagem e um chamado.
    /// </para>
    /// </summary>
    internal static Image? CarregarLogo()
    {
        var caminho = Path.Combine(AppContext.BaseDirectory, CaminhoLogo);
        if (!File.Exists(caminho)) return null;
        try
        {
            using var original = Image.FromFile(caminho);
            return new Bitmap(original);
        }
        catch
        {
            return null;
        }
    }

    /// <summary>
    /// O MESMO logotipo, com o texto em branco: a versao para fundo escuro.
    /// </summary>
    /// <remarks>
    /// <para>
    /// NAO E UM ARQUIVO NOVO, e sim o PNG distribuido com os pixels de CARVAO repintados. So eles:
    /// o teste exige cinza (R, G e B a menos de 24 de distancia um do outro) e escuro (R abaixo de
    /// 150), o que descreve o texto #3E4140 e nenhuma das duas cores da marca - a oliva #848C59
    /// tem 51 de diferenca entre G e B, e o ambar #E0A03B tem R=224. As laminas saem intactas.
    /// </para>
    /// <para>
    /// A transparencia do pixel e preservada, e por isso a borda do texto continua suave: repintar
    /// so o RGB de um ARGB nao premultiplicado mantem o antisserrilhado que o arquivo ja traz.
    /// </para>
    /// <para>
    /// Uma copia por processo. A conversao varre 900x318 pixels, e refazer isso a cada Paint da
    /// lateral seria pagar a varredura em todo redesenho da janela.
    /// </para>
    /// </remarks>
    internal static Image? CarregarLogoClaro()
    {
        if (logoClaro is not null) return logoClaro;
        if (CarregarLogo() is not Bitmap mapa) return null;

        var area = new Rectangle(0, 0, mapa.Width, mapa.Height);
        var dados = mapa.LockBits(area, System.Drawing.Imaging.ImageLockMode.ReadWrite,
            System.Drawing.Imaging.PixelFormat.Format32bppArgb);
        try
        {
            var bytes = new byte[Math.Abs(dados.Stride) * dados.Height];
            System.Runtime.InteropServices.Marshal.Copy(dados.Scan0, bytes, 0, bytes.Length);
            for (var i = 0; i + 3 < bytes.Length; i += 4)
            {
                // BGRA, nessa ordem, e o alfa fica onde esta.
                int azul = bytes[i], verde = bytes[i + 1], vermelho = bytes[i + 2], alfa = bytes[i + 3];
                if (alfa == 0) continue;
                if (Math.Abs(vermelho - verde) >= 24 || Math.Abs(verde - azul) >= 24 || vermelho >= 150) continue;
                bytes[i] = bytes[i + 1] = bytes[i + 2] = 255;
            }
            System.Runtime.InteropServices.Marshal.Copy(bytes, 0, dados.Scan0, bytes.Length);
        }
        finally
        {
            mapa.UnlockBits(dados);
        }

        return logoClaro = mapa;
    }

    private static Image? logoClaro;

    /// <summary>
    /// Fundo bisado: aneis retangulares concentricos, escuros na borda e quentes no centro.
    /// <para>
    /// As DUAS cores da marca entram aqui: o verde domina as bordas e o ambar aquece o nucleo,
    /// que e o que da o ar de bisel das telas irmas. Um gradiente de uma cor so ficava chapado.
    /// </para>
    /// </summary>
    internal static void PintarFundo(Graphics g, Rectangle area)
    {
        if (area.Width <= 0 || area.Height <= 0) return;

        g.SmoothingMode = SmoothingMode.None;

        const int aneis = 64;
        for (var i = 0; i < aneis; i++)
        {
            var t = i / (float)(aneis - 1);

            // Da borda para o centro: verde escuro -> verde -> ambar profundo. O ambar entra so no
            // terco final, senao o fundo vira laranja e deixa de parecer a marca.
            Color cor = t < 0.62f
                ? Misturar(VerdeEscuro, Verde, t / 0.62f)
                : Misturar(Verde, AmbarProfundo, (t - 0.62f) / 0.38f * 0.55f);

            var encolhimentoX = (int)(area.Width / 2f * t);
            var encolhimentoY = (int)(area.Height / 2f * t);
            var anel = Rectangle.Inflate(area, -encolhimentoX, -encolhimentoY);
            if (anel.Width <= 0 || anel.Height <= 0) break;

            using var pincel = new SolidBrush(cor);
            g.FillRectangle(pincel, anel);
        }
    }

    /// <summary>
    /// A mesma cor lavada em branco, para fundo de selo e de quadro de icone.
    /// </summary>
    /// <remarks>
    /// O tom claro NASCE DA COR DA MARCA, em vez de ser um pastel escolhido a parte: assim o
    /// quadro do icone e a cor do icone sao a mesma tinta em duas forcas, e mudar o verde ou o
    /// ambar em um lugar so acerta os dois.
    /// </remarks>
    /// <param name="quanto">0 devolve a cor como esta; 1 devolve branco.</param>
    internal static Color Clarear(Color cor, float quanto) => Misturar(cor, Color.White, quanto);

    private static Color Misturar(Color de, Color para, float t)
    {
        t = Math.Clamp(t, 0f, 1f);
        return Color.FromArgb(
            (int)(de.R + (para.R - de.R) * t),
            (int)(de.G + (para.G - de.G) * t),
            (int)(de.B + (para.B - de.B) * t));
    }

    /// <summary>
    /// Desenha a marca quando o arquivo do logotipo ainda nao existe: as duas laminas curvas, em
    /// verde e ambar, com o nome ao lado. E uma APROXIMACAO para avaliar a composicao — o logotipo
    /// oficial entra assim que o PNG for distribuido, e esta funcao deixa de ser usada.
    /// </summary>
    internal static void DesenharMarcaAproximada(Graphics g, Rectangle area)
    {
        g.SmoothingMode = SmoothingMode.AntiAlias;

        var lado = Math.Min(area.Height, area.Width / 3);
        if (lado < 8) return;

        var origem = new Rectangle(area.Left, area.Top + (area.Height - lado) / 2, lado, lado);

        // Duas laminas: a de cima verde, a de baixo ambar, como no logotipo.
        DesenharLamina(g, origem, Verde, 0.00f, 0.52f);
        DesenharLamina(g, origem, Ambar, 0.30f, 0.52f);

        var textoEsquerda = origem.Right + lado / 6;
        var larguraTexto = area.Right - textoEsquerda;
        if (larguraTexto <= 0) return;

        using var fonteNome = new Font("Segoe UI", lado * 0.42f, FontStyle.Bold, GraphicsUnit.Pixel);
        using var fonteLinha = new Font("Segoe UI", lado * 0.17f, FontStyle.Regular, GraphicsUnit.Pixel);
        using var tinta = new SolidBrush(Carvao);

        var alturaNome = fonteNome.GetHeight(g);
        g.DrawString("FUGA S/A", fonteNome, tinta, textoEsquerda, origem.Top + lado * 0.12f);
        g.DrawString("ENERGIAS RENOVÁVEIS", fonteLinha, tinta, textoEsquerda + 2, origem.Top + lado * 0.12f + alturaNome);
    }

    private static void DesenharLamina(Graphics g, Rectangle quadro, Color cor, float deslocamento, float espessura)
    {
        var l = quadro.Width;
        var topo = quadro.Top + l * deslocamento;

        using var caminho = new GraphicsPath();
        caminho.AddBezier(
            new PointF(quadro.Left + l * 0.05f, topo),
            new PointF(quadro.Left + l * 0.95f, topo + l * 0.02f),
            new PointF(quadro.Left + l * 0.22f, topo + l * 0.18f),
            new PointF(quadro.Left + l * 0.16f, topo + l * espessura));
        caminho.AddBezier(
            new PointF(quadro.Left + l * 0.16f, topo + l * espessura),
            new PointF(quadro.Left + l * 0.30f, topo + l * 0.20f),
            new PointF(quadro.Left + l * 0.80f, topo + l * 0.12f),
            new PointF(quadro.Left + l * 0.05f, topo));
        caminho.CloseFigure();

        using var pincel = new SolidBrush(cor);
        g.FillPath(pincel, caminho);
    }
}
