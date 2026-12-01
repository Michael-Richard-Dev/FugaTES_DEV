namespace FugaTES.WinForms;

/// <summary>As tres areas de seguranca do FugaTES.</summary>
public enum AreaSeguranca{Usuarios,Perfis,Sessoes}

/// <summary>
/// Menu de seguranca: Usuarios, Perfis e permissoes, e Sessoes ativas. Mesmo molde de FrmModulos
/// e do menu de Cadastros, porque e a mesma coisa: um menu de uma coluna aberto do painel.
/// <para>
/// O DESTINO de cada botao ainda nao foi definido (01/12/2026). A tela recebe um delegate de
/// abertura, como FrmModulos faz, entao ligar cada area depois e uma linha — e enquanto nao houver
/// destino o botao DIZ isso em vez de nao reagir ao clique, que pareceria defeito.
/// </para>
/// <para>
/// O QUE EXISTE HOJE POR TRAS DE CADA UMA, para quem for liga-las:
/// <list type="bullet">
/// <item>Usuarios — a tabela <c>fugates.usuario</c> existe nos quatro bancos, com os mesmos quatro
/// usuarios, e e dela que o login le. Uma tela de leitura sairia da API privada; escrita exigiria
/// um caminho novo, porque a identidade daquela API e GET-only por desenho.</item>
/// <item>Perfis e permissoes — nao ha nada no banco. E tela e modelo novos, de ponta a ponta.</item>
/// <item>Sessoes ativas — nao ha nada no banco. O desktop hoje nao registra sessao em lugar
/// nenhum: o login confere a senha e abre o painel, sem deixar rastro consultavel.</item>
/// </list>
/// Isto esta escrito aqui, e nao numa conversa, porque a diferenca entre "falta ligar o botao" e
/// "falta a metade de baixo do sistema" e o que decide o tamanho do proximo passo.
/// </para>
/// </summary>
public partial class FrmSeguranca : Form
{
    // Retorna null quando a area nao tem destino. Mesma assinatura que FrmModulos usa, de
    // proposito: quem for ligar uma das duas ja conhece a outra.
    private readonly Func<AreaSeguranca,Form?>? abrirArea;

    public FrmSeguranca(Func<AreaSeguranca,Form?>? abrirArea=null)
    {
        InitializeComponent();
        this.abrirArea=abrirArea;
        usuarios.Click+=(_,_)=>Abrir(AreaSeguranca.Usuarios);
        perfis.Click+=(_,_)=>Abrir(AreaSeguranca.Perfis);
        sessoes.Click+=(_,_)=>Abrir(AreaSeguranca.Sessoes);
        voltar.Click+=(_,_)=>Close();
    }

    private void Abrir(AreaSeguranca area)
    {
        using var destino=abrirArea?.Invoke(area);
        if(destino is not null)
        {
            destino.ShowDialog(this);
            return;
        }

        MessageBox.Show(
            this,
            $"{NomeArea(area)}: destino ainda não definido.",
            "Segurança",
            MessageBoxButtons.OK,
            MessageBoxIcon.Information);
    }

    internal static string NomeArea(AreaSeguranca area)=>area switch
    {
        AreaSeguranca.Usuarios=>"Usuários",
        AreaSeguranca.Perfis=>"Perfis e permissões",
        AreaSeguranca.Sessoes=>"Sessões ativas",
        _=>throw new ArgumentOutOfRangeException(nameof(area))
    };
}
