using System.ComponentModel;
using System.Drawing.Drawing2D;

namespace FugaTES.WinForms.Controles;

/// <summary>
/// Painel de cantos arredondados: o corpo dos cartoes e o quadro do icone dentro deles.
/// </summary>
/// <remarks>
/// <para>
/// E O MESMO DESENHO DO RoundedPanel DO FugaPET, reescrito aqui em vez de copiado: la o controle
/// carrega sombra configuravel, e nos cartoes daquela tela a sombra esta DESLIGADA (ShadowBlur=0,
/// ShadowOffsetY=0). Trazer o codigo da sombra seria trazer uma opcao que ninguem usa e que
/// mudaria a conta da area util sem aparecer na tela.
/// </para>
/// <para>
/// O RETANGULO PERDE UM PIXEL de largura e de altura de proposito: o traco da borda e centrado no
/// caminho, entao sem esse desconto a metade de fora do traco cairia fora do controle e o lado
/// direito e o de baixo apareceriam mais finos que os outros dois.
/// </para>
/// </remarks>
public class PainelArredondado : Panel
{
    private Color corDaBorda = IdentidadeVisualFugaTes.BordaCampo;
    private Color corDoFundo = Color.White;

    [DesignerSerializationVisibility(DesignerSerializationVisibility.Hidden)]
    public int RaioDoCanto { get; set; } = 8;

    [DesignerSerializationVisibility(DesignerSerializationVisibility.Hidden)]
    public int EspessuraDaBorda { get; set; } = 1;

    [DesignerSerializationVisibility(DesignerSerializationVisibility.Hidden)]
    public Color CorDaBorda
    {
        get => corDaBorda;
        set { if (corDaBorda != value) { corDaBorda = value; Invalidate(); } }
    }

    [DesignerSerializationVisibility(DesignerSerializationVisibility.Hidden)]
    public Color CorDoFundo
    {
        get => corDoFundo;
        set { if (corDoFundo != value) { corDoFundo = value; Invalidate(); } }
    }

    public PainelArredondado()
    {
        DoubleBuffered = true;
        BackColor = Color.Transparent;
    }

    protected override void OnPaint(PaintEventArgs e)
    {
        e.Graphics.SmoothingMode = SmoothingMode.AntiAlias;

        var area = ClientRectangle;
        area.Width -= 1;
        area.Height -= 1;
        if (area.Width <= 0 || area.Height <= 0) return;

        using var caminho = Contorno(area, RaioDoCanto);
        using (var pincel = new SolidBrush(CorDoFundo)) e.Graphics.FillPath(pincel, caminho);
        if (EspessuraDaBorda > 0)
        {
            using var caneta = new Pen(CorDaBorda, EspessuraDaBorda);
            e.Graphics.DrawPath(caneta, caminho);
        }
    }

    protected override void OnResize(EventArgs e)
    {
        base.OnResize(e);
        Invalidate();
    }

    private static GraphicsPath Contorno(Rectangle area, int raio)
    {
        var caminho = new GraphicsPath();
        var diametro = Math.Max(1, raio * 2);
        var canto = new Rectangle(area.Location, new Size(diametro, diametro));

        caminho.AddArc(canto, 180, 90);
        canto.X = area.Right - diametro;
        caminho.AddArc(canto, 270, 90);
        canto.Y = area.Bottom - diametro;
        caminho.AddArc(canto, 0, 90);
        canto.X = area.Left;
        caminho.AddArc(canto, 90, 90);
        caminho.CloseFigure();
        return caminho;
    }
}
