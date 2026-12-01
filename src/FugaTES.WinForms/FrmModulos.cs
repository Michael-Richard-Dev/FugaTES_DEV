namespace FugaTES.WinForms;

/// <summary>Modulos do FugaTES, no mesmo molde do menu de Cadastros.</summary>
public enum ModuloFugaTes{Acm,Mm,Sd}

/// <summary>
/// Menu de modulos: ACM, MM e SD.
/// <para>
/// O DESTINO de cada botao ainda nao foi definido (17/11/2026). A tela recebe um delegate de
/// abertura, como FrmCadastros faz, entao ligar cada modulo depois e uma linha — e enquanto nao
/// houver destino o botao diz isso em vez de nao reagir ao clique, que pareceria defeito.
/// </para>
/// </summary>
public partial class FrmModulos : Form
{
    // Retorna null quando o modulo nao tem destino (SD) ou quando o modo atual nao o oferece — em
    // demonstracao o MM fica indisponivel, como o botao de Integracoes ficava desabilitado.
    private readonly Func<ModuloFugaTes,Form?>? abrirModulo;
    private readonly Func<EntradaAcm,Form?>? abrirEntradaAcm;
    private readonly bool sdDisponivel;

    /// <param name="areas">
    /// O que o perfil de quem entrou alcanca. O padrao abre os tres, para quem ja chamava isto
    /// sem perfil continuar recebendo o que recebia.
    /// </param>
    public FrmModulos(Func<ModuloFugaTes,Form?>? abrirModulo=null,Func<EntradaAcm,Form?>? abrirEntradaAcm=null,bool sdDisponivel=true,
        FugaTES.Aplicacao.Consultas.Seguranca.AreaAcesso areas=
            FugaTES.Aplicacao.Consultas.Seguranca.AreaAcesso.ModuloAcm|
            FugaTES.Aplicacao.Consultas.Seguranca.AreaAcesso.ModuloMm|
            FugaTES.Aplicacao.Consultas.Seguranca.AreaAcesso.ModuloSd)
    {
        InitializeComponent();

        // ESCONDE o que o perfil nao alcanca, em vez de desabilitar: botao cinza anuncia que o
        // modulo existe a quem nao deveria nem saber disso. O painel ja nao mostra o botao Modulo
        // quando o perfil nao alcanca nenhum dos tres, entao aqui sempre sobra ao menos um.
        acm.Visible=(areas&FugaTES.Aplicacao.Consultas.Seguranca.AreaAcesso.ModuloAcm)!=0;
        mm.Visible =(areas&FugaTES.Aplicacao.Consultas.Seguranca.AreaAcesso.ModuloMm )!=0;
        sd.Visible =(areas&FugaTES.Aplicacao.Consultas.Seguranca.AreaAcesso.ModuloSd )!=0;
        this.abrirModulo=abrirModulo;
        this.abrirEntradaAcm=abrirEntradaAcm;
        this.sdDisponivel=sdDisponivel;
        acm.Click+=(_,_)=>Abrir(ModuloFugaTes.Acm);
        mm.Click+=(_,_)=>Abrir(ModuloFugaTes.Mm);
        sd.Click+=(_,_)=>Abrir(ModuloFugaTes.Sd);
        voltar.Click+=(_,_)=>Close();
    }

    private void Abrir(ModuloFugaTes modulo)
    {
        // ACM e SD tem submenu proprio. Eles nao passam pelo delegate porque nao sao destinos: sao
        // outros menus. So o MM abre uma tela direto.
        if(modulo==ModuloFugaTes.Acm)
        {
            using var acm=new FrmModuloAcm(abrirEntradaAcm);
            acm.ShowDialog(this);
            return;
        }

        if(modulo==ModuloFugaTes.Sd)
        {
            using var sd=new FrmModuloSd(sdDisponivel);
            sd.ShowDialog(this);
            return;
        }

        using var destino=abrirModulo?.Invoke(modulo);
        if(destino is not null)
        {
            destino.ShowDialog(this);
            return;
        }

        MessageBox.Show(
            this,
            $"Módulo {NomeModulo(modulo)}: destino ainda não definido.",
            "Módulos",
            MessageBoxButtons.OK,
            MessageBoxIcon.Information);
    }

    internal static string NomeModulo(ModuloFugaTes modulo)=>modulo switch
    {
        ModuloFugaTes.Acm=>"ACM",
        ModuloFugaTes.Mm=>"MM",
        ModuloFugaTes.Sd=>"SD",
        _=>throw new ArgumentOutOfRangeException(nameof(modulo))
    };
}
