namespace FugaTES.WinForms;

/// <summary>
/// Poe o icone do FugaTES em TODAS as janelas do sistema, sem uma linha em cada uma.
/// </summary>
/// <remarks>
/// <para>
/// O ICONE DO EXECUTAVEL NAO BASTA, e isto foi MEDIDO antes de escrever esta classe. A suposicao
/// natural - "o .exe tem icone, logo as janelas herdam" - e falsa no WinForms do .NET 10: um
/// formulario sem Icon proprio usa Form.DefaultIcon, que vem de um recurso de dentro do proprio
/// WinForms (wfc.ico) e nao do executavel. Na conferencia, o executavel ja carregava o icone
/// novo e as sete telas abertas continuavam todas com o mesmo icone generico.
/// </para>
/// <para>
/// E UM VIGIA, e nao uma chamada por tela. O FugaPET resolve com
/// <c>IconeJanelaHelper.AplicarIconePadrao(this)</c> escrito em cada formulario; sao 28 telas
/// aqui, e esse jeito depende de ninguem esquecer a linha na proxima. Ligado uma vez na partida,
/// <see cref="Application.Idle"/> aplica o icone a qualquer janela aberta - inclusive as que
/// forem criadas depois, por qualquer frente, sem que ninguem precise lembrar desta classe.
/// </para>
/// <para>
/// O ICONE VEM DE DENTRO DO BINARIO, e nao de um arquivo ao lado dele. A primeira versao lia
/// Recursos\fugates.ico da pasta do executavel, como o FugaPET faz, e a publicacao mostrou por que
/// isso nao serve aqui: o nosso publicador troca so "*.dll", "*.exe" e "*.pdb", entao um arquivo
/// NOVO em Recursos nao chega as pastas instaladas. Depois de publicar, o .exe dos quatro
/// ambientes tinha o icone e o arquivo nao existia em nenhum deles - as janelas teriam ficado no
/// icone generico, em silencio, porque a falta de arquivo e tratada como "sem icone".
/// </para>
/// <para>
/// MESMO ASSIM A AUSENCIA NAO DERRUBA NADA: se o recurso nao estiver la, a janela abre com o
/// icone generico, que e feio, enquanto uma excecao aqui seria um sistema que nao abre por causa
/// de uma imagem. E a mesma escolha de <see cref="IdentidadeVisualFugaTes.CarregarLogo"/>.
/// </para>
/// </remarks>
internal static class IconeDaJanela
{
    /// <summary>O nome logico do recurso embutido, fixado no .csproj.</summary>
    internal const string NomeDoRecurso = "FugaTES.icone";

    private static Icon? icone;
    private static bool carregado;
    private static bool vigiando;

    /// <summary>O icone do sistema, ou null quando o recurso nao esta no binario.</summary>
    internal static Icon? Icone
    {
        get
        {
            if (carregado) return icone;
            carregado = true;
            try
            {
                using var fluxo = typeof(IconeDaJanela).Assembly.GetManifestResourceStream(NomeDoRecurso);
                icone = fluxo is null ? null : new Icon(fluxo);
            }
            catch { icone = null; }
            return icone;
        }
    }

    /// <summary>Liga o vigia. Chamar uma vez, na partida; chamadas repetidas nao fazem nada.</summary>
    internal static void Vigiar()
    {
        if (vigiando || Icone is null) return;
        vigiando = true;
        Application.Idle += (_, _) => AplicarNasAbertas();
    }

    /// <summary>Poe o icone em toda janela aberta que ainda nao o tenha.</summary>
    /// <remarks>
    /// A LISTA E COPIADA ANTES DE PERCORRER: <see cref="Application.OpenForms"/> muda quando uma
    /// janela fecha, e fechar uma janela durante este laco - que e o que acontece ao sair de um
    /// dialogo - lancaria InvalidOperationException em cima de um evento de ociosidade.
    /// </remarks>
    internal static void AplicarNasAbertas()
    {
        var nosso = Icone;
        if (nosso is null) return;

        foreach (var janela in Application.OpenForms.Cast<Form>().ToArray())
        {
            if (janela.IsDisposed || janela.Disposing) continue;
            if (ReferenceEquals(janela.Icon, nosso)) continue;
            try { janela.Icon = nosso; }
            catch (ObjectDisposedException) { }   // fechou entre a copia da lista e esta linha
        }
    }
}
