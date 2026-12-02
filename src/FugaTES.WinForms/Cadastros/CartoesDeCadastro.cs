using FugaTES.WinForms.Controles;
using FugaTES.WinForms.Transportadoras.MasterdataR3;

namespace FugaTES.WinForms.Cadastros;

/// <summary>Os cartoes do menu Cadastro: emissor, material, motorista, transportadora e veiculo.</summary>
/// <remarks>
/// <para>
/// Mesma tela de cartoes do menu Modulo - ver <see cref="TelaDeCartoes{T}"/> -, so que com esta
/// lista. O desenho nao se repete aqui de proposito: uma correcao de layout vale para os dois
/// menus de uma vez.
/// </para>
/// <para>
/// A ORDEM E OS NOMES SAO OS DO MENU ANTIGO, e os nomes vem de
/// <see cref="FrmCadastros.NomeCategoria"/>, que ja era a fonte deles: emissor, material,
/// motorista, transportadora e veiculo, nessa sequencia. Quem usava a tela procura o cartao no
/// lugar onde o botao estava.
/// </para>
/// <para>
/// OS CINCO ABREM SEMPRE, e por isso nenhum cartao nasce indisponivel: FrmCadastros.CriarMenu
/// devolve uma tela para toda categoria, inclusive em demonstracao - la o destino troca para a de
/// Guardian, em vez de sumir. O que muda em demonstracao e o que a tela mostra, e nao se ela abre.
/// </para>
/// <para>
/// OS ICONES SAO DA FONTE DO WINDOWS (Segoe MDL2 Assets), escapados e com nome pelo mesmo motivo
/// de <see cref="Modulos.CartoesDeModulos"/>, e cada um foi conferido numa tira renderizada antes
/// de escolher: nota, caixa, pessoa, caminhao e carro.
/// </para>
/// </remarks>
internal static class CartoesDeCadastro
{
    private const char IconeEmissor = '\uE9F9';
    private const char IconeMaterial = '\uE7B8';
    private const char IconeMotorista = '\uE77B';
    private const char IconeTransportadora = '\uE806';
    private const char IconeVeiculo = '\uE804';

    internal static TelaDeCartoes<CategoriaMasterdataR3> Criar()
    {
        var cartoes = new List<CartaoDoMenu<CategoriaMasterdataR3>>
        {
            new(CategoriaMasterdataR3.Emissores, FrmCadastros.NomeCategoria(CategoriaMasterdataR3.Emissores),
                "Emissores lidos do SAP.", IconeEmissor, IdentidadeVisualFugaTes.Verde, Keys.F1, true),

            new(CategoriaMasterdataR3.Materiais, FrmCadastros.NomeCategoria(CategoriaMasterdataR3.Materiais),
                "Materiais lidos do SAP.", IconeMaterial, IdentidadeVisualFugaTes.Ambar, Keys.F2, true),

            new(CategoriaMasterdataR3.Motoristas, FrmCadastros.NomeCategoria(CategoriaMasterdataR3.Motoristas),
                "Motoristas no Guardian.", IconeMotorista, IdentidadeVisualFugaTes.VerdeEscuro, Keys.F3, true),

            new(CategoriaMasterdataR3.Transportadoras, FrmCadastros.NomeCategoria(CategoriaMasterdataR3.Transportadoras),
                "Transportadoras do SAP e do Guardian.", IconeTransportadora, IdentidadeVisualFugaTes.Verde, Keys.F4, true),

            new(CategoriaMasterdataR3.Veiculos, FrmCadastros.NomeCategoria(CategoriaMasterdataR3.Veiculos),
                "Veículos no Guardian.", IconeVeiculo, IdentidadeVisualFugaTes.Ambar, Keys.F5, true),
        };

        return new TelaDeCartoes<CategoriaMasterdataR3>("Cadastros do FugaTES", cartoes);
    }
}
