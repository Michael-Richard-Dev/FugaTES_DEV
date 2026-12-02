namespace FugaTES.WinForms;

/// <summary>As duas areas de seguranca do FugaTES.</summary>
/// <remarks>
/// <para>
/// MOROU EM FrmSeguranca ATE 02/12/2026, junto com o menu de botoes. O menu saiu quando a
/// seguranca passou a aparecer em cartoes na area de conteudo - ver
/// <see cref="Seguranca.CartoesDeSeguranca"/> -, e o enum ficou: ele e a identidade das duas
/// areas, e nao um detalhe daquela janela.
/// </para>
/// <para>
/// HOUVE UM TERCEIRO VALOR, "Sessoes ativas", removido em 01/12/2026 a pedido do operador. Ele
/// nasceu sem destino porque o desktop nao registra sessao em lugar nenhum: o login confere a
/// senha e abre o painel, sem deixar rastro consultavel.
/// </para>
/// </remarks>
public enum AreaSeguranca
{
    Usuarios,
    Perfis,
}

/// <summary>O nome de cada area, como ele aparece na tela.</summary>
internal static class AreasSeguranca
{
    internal static string Nome(AreaSeguranca area) => area switch
    {
        AreaSeguranca.Usuarios => "Usuários",
        AreaSeguranca.Perfis => "Perfis e permissões",
        _ => throw new ArgumentOutOfRangeException(nameof(area)),
    };
}
