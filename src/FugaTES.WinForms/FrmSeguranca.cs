namespace FugaTES.WinForms;

/// <summary>As duas areas de seguranca do FugaTES.</summary>
public enum AreaSeguranca{Usuarios,Perfis}

/// <summary>
/// Menu de seguranca: Usuarios, e Perfis e permissoes. Mesmo molde de FrmModulos e do menu de
/// Cadastros, porque e a mesma coisa: um menu de uma coluna aberto do painel.
/// </summary>
/// <remarks>
/// <para>
/// AS DUAS AREAS TEM DESTINO. O delegate continua devolvendo <c>Form?</c> e o botao continua
/// sabendo anunciar a falta de destino - nao por sobra, mas porque Usuarios depende da sessao
/// unificada e devolve nulo sem ela. Um botao que nao reage ao clique pareceria defeito.
/// </para>
/// <para>
/// HOUVE UM TERCEIRO BOTAO, "Sessoes ativas", removido em 01/12/2026 a pedido do operador. Ele
/// nasceu sem destino porque o desktop nao registra sessao em lugar nenhum: o login confere a
/// senha e abre o painel, sem deixar rastro consultavel. Um botao que so anunciava a propria
/// ausencia nao valia o espaco, e o conceito saiu inteiro - enum, botao e texto - em vez de ficar
/// como lembrete no codigo.
/// </para>
/// </remarks>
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
        _=>throw new ArgumentOutOfRangeException(nameof(area))
    };
}
