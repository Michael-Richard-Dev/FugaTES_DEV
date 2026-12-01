namespace FugaTES.WinForms;

/// <summary>
/// Menu do modulo SD: Ordem de venda e Pesagem.
/// <para>
/// As duas entradas vieram dos botoes "Ordens de venda (SD) — leitura SAP" e "Devolutivas do
/// Guardian (SD) — pesagens", da tela de Integracoes. As composicoes sao as MESMAS, para nao
/// existir um segundo jeito de abrir as mesmas telas.
/// </para>
/// </summary>
public partial class FrmModuloSd : Form
{
    private readonly bool disponivel;

    /// <param name="disponivel">
    /// Falso em sessao de demonstracao. Em Integracoes os dois botoes ficavam DESABILITADOS nesse
    /// caso — o SAP ali e consulta manual por BP, e abrir a varredura daria a impressao de uma
    /// busca que a sessao nao faz. Aqui vale o mesmo.
    /// </param>
    public FrmModuloSd(bool disponivel=true)
    {
        InitializeComponent();
        this.disponivel=disponivel;
        ordemVenda.Enabled=disponivel;
        pesagem.Enabled=disponivel;
        ordemVenda.Click+=(_,_)=>AbrirOrdemVenda();
        pesagem.Click+=async(_,_)=>await AbrirPesagemAsync();
        voltar.Click+=(_,_)=>Close();
    }

    private void AbrirOrdemVenda()
    {
        if(!disponivel)return;
        using var tela=Sd.OrdensVendaSdComposition.Criar();
        tela.ShowDialog(this);
    }

    // Abertura ASSINCRONA, como em Integracoes: a conexao com o 5433 sobe um tunel SSH, e esperar
    // por ele na thread da interface trava a janela. O botao fica desabilitado durante a abertura
    // para nao abrir duas vezes.
    private async Task AbrirPesagemAsync()
    {
        if(!disponivel)return;
        pesagem.Enabled=false;
        try
        {
            using var tela=await Sd.DevolutivasSdComposition.CriarAsync(CancellationToken.None);
            tela.ShowDialog(this);
        }
        finally
        {
            if(!IsDisposed)pesagem.Enabled=disponivel;
        }
    }
}
