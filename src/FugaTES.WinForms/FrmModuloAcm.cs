namespace FugaTES.WinForms;

/// <summary>Entradas do modulo ACM.</summary>
public enum EntradaAcm{Contrato,Protocolo,Pesagem}

/// <summary>
/// Menu do modulo ACM: Contrato, Protocolo e Pesagem.
/// <para>
/// Mesmo molde de FrmCadastros e FrmModulos. O DESTINO de cada entrada ainda nao foi definido
/// (17/11/2026): a tela recebe um delegate de abertura e, enquanto ele for nulo, o botao diz isso
/// em vez de nao reagir ao clique — botao inerte parece defeito para quem opera.
/// </para>
/// </summary>
public partial class FrmModuloAcm : Form
{
    // Retorna null quando AQUELA entrada nao tem destino (ex.: Pesagem, que nao existe no ACM) ou
    // quando o modo atual nao a oferece — fora do modo unificado nao ha leitor de protocolos.
    private readonly Func<EntradaAcm,Form?>? abrirEntrada;

    public FrmModuloAcm(Func<EntradaAcm,Form?>? abrirEntrada=null)
    {
        InitializeComponent();
        this.abrirEntrada=abrirEntrada;
        contrato.Click+=(_,_)=>Abrir(EntradaAcm.Contrato);
        protocolo.Click+=(_,_)=>Abrir(EntradaAcm.Protocolo);
        pesagem.Click+=(_,_)=>Abrir(EntradaAcm.Pesagem);
        voltar.Click+=(_,_)=>Close();
    }

    private void Abrir(EntradaAcm entrada)
    {
        using var destino=abrirEntrada?.Invoke(entrada);
        if(destino is not null)
        {
            destino.ShowDialog(this);
            return;
        }

        MessageBox.Show(
            this,
            $"ACM / {NomeEntrada(entrada)}: destino ainda não definido.",
            "ACM",
            MessageBoxButtons.OK,
            MessageBoxIcon.Information);
    }

    internal static string NomeEntrada(EntradaAcm entrada)=>entrada switch
    {
        EntradaAcm.Contrato=>"Contrato",
        EntradaAcm.Protocolo=>"Protocolo",
        EntradaAcm.Pesagem=>"Pesagem",
        _=>throw new ArgumentOutOfRangeException(nameof(entrada))
    };
}
