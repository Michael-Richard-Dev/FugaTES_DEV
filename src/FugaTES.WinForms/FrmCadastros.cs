using FugaTES.WinForms.Transportadoras.MasterdataR3;
namespace FugaTES.WinForms;
public partial class FrmCadastros : Form
{
    private readonly Func<CategoriaMasterdataR3,Form> abrirCategoria;
    public FrmCadastros(Func<CategoriaMasterdataR3,Form>? abrirCategoria=null)
    {
        InitializeComponent();
        this.abrirCategoria=abrirCategoria??CriarTelaPadrao;
        emissor.Click+=(_,_)=>Abrir(CategoriaMasterdataR3.Emissores);
        material.Click+=(_,_)=>Abrir(CategoriaMasterdataR3.Materiais);
        motorista.Click+=(_,_)=>Abrir(CategoriaMasterdataR3.Motoristas);
        transportadora.Click+=(_,_)=>Abrir(CategoriaMasterdataR3.Transportadoras);
        veiculo.Click+=(_,_)=>Abrir(CategoriaMasterdataR3.Veiculos);
        voltar.Click+=(_,_)=>Close();
    }
    /// <summary>
    /// Monta o menu de cadastros com a MESMA regra de origem usada na tela de Integracoes.
    /// <para>
    /// Existe para ter um unico lugar. Ate 17/11/2026 essa decisao vivia inline no clique de
    /// "Cadastros" dentro de FrmIntegracoes. Ao ganhar uma segunda entrada — o botao "Cadastro" do
    /// painel inicial — duplicar o trecho faria as duas portas divergirem com o tempo, e a diferenca
    /// so apareceria em modo demo ou somente-leitura, que e justamente onde ela importa.
    /// </para>
    /// </summary>
    internal static FrmCadastros CriarMenu(
        Transportadoras.CarrierDesktopLifecycle? lifecycle,
        Transportadoras.SafeDemoReadOnlySessionR50? demo,
        Func<FrmTransportadoraMasterdata>? carriersRead,
        bool somenteLeitura)
        => new(categoria =>
        {
            if(categoria==CategoriaMasterdataR3.Emissores&&demo is null)
                return Cadastros.EmissoresSapComposition.Criar();
            if(demo is null&&(categoria==CategoriaMasterdataR3.Materiais||categoria==CategoriaMasterdataR3.Transportadoras))
                return Cadastros.CadastrosSapComposition.Criar(categoria==CategoriaMasterdataR3.Materiais
                    ?FugaTES.Aplicacao.Consultas.CadastrosSap.CategoriaCadastroSap.Materiais
                    :FugaTES.Aplicacao.Consultas.CadastrosSap.CategoriaCadastroSap.Transportadoras);
            if(categoria==CategoriaMasterdataR3.Transportadoras)
                return demo is not null
                    ?new FrmCadastrosGuardianR3(lifecycle?.Masterdata,lifecycle,demo,categoria)
                    :carriersRead?.Invoke()??new FrmTransportadoraMasterdata(readOnly:somenteLeitura);
            return new FrmCadastrosGuardianR3(lifecycle?.Masterdata,lifecycle,demo,categoria);
        });

    private void Abrir(CategoriaMasterdataR3 categoria)
    {
        using var tela=abrirCategoria(categoria);
        tela.ShowDialog(this);
    }
    private static Form CriarTelaPadrao(CategoriaMasterdataR3 categoria)
        =>categoria==CategoriaMasterdataR3.Emissores
            ?Cadastros.EmissoresSapComposition.Criar()
            :categoria is CategoriaMasterdataR3.Transportadoras or CategoriaMasterdataR3.Materiais
            ?Cadastros.CadastrosSapComposition.Criar(categoria==CategoriaMasterdataR3.Materiais?FugaTES.Aplicacao.Consultas.CadastrosSap.CategoriaCadastroSap.Materiais:FugaTES.Aplicacao.Consultas.CadastrosSap.CategoriaCadastroSap.Transportadoras)
            :new FrmCadastrosGuardianR3(null,null,null,categoria);
    internal static string NomeCategoria(CategoriaMasterdataR3 categoria)=>categoria switch
    {
        CategoriaMasterdataR3.Emissores=>"Emissor",
        CategoriaMasterdataR3.Materiais=>"Material",
        CategoriaMasterdataR3.Motoristas=>"Motorista",
        CategoriaMasterdataR3.Transportadoras=>"Transportadora",
        CategoriaMasterdataR3.Veiculos=>"Veículo",
        _=>throw new ArgumentOutOfRangeException(nameof(categoria))
    };
}
