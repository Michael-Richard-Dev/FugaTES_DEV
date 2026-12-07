namespace FugaTES.Aplicacao.Configuracao;

/// <summary>A rota publica em que o Guardian devolve a pesagem de VENDA de um ambiente.</summary>
/// <param name="Ambiente">O mesmo nome usado em <see cref="AmbientesBanco"/> e <see cref="AmbientesSap"/>.</param>
/// <param name="Caminho">O caminho exato, como o nginx o expoe.</param>
public sealed record RotaRetornoSd(string Ambiente, string Caminho);

/// <summary>
/// A ROTA DE RETORNO DO SD E DO AMBIENTE, E NAO UMA CONSTANTE.
///
/// O valor vai DENTRO do pre-cadastro que mandamos ao Guardian, dizendo onde devolver a pesagem.
/// Ate 07/11/2026 a tela de Ordens de Venda mandava uma constante fixa no codigo apontando para
/// https://webhook.site/&lt;uuid&gt; - um servico publico de captura. Consequencia: toda pesagem de
/// protocolo criado pelo desktop era devolvida LA, nunca chegava a nossa rota, e a guarda de
/// ambiente da devolutiva (campo 1006) nunca a via. O rotulo existia e a protecao nao alcancava.
///
/// O nginx da VM expoe /venda para o DEV110 e /venda-qas120 para o QAS120, e traduz os dois para o
/// mesmo caminho canonico no receptor de cada ambiente. Por isso o CAMINHO e derivado do ambiente,
/// e o HOST vem do perfil: so o operador sabe por qual nome o Guardian alcanca a VM.
///
/// Um motor do QAS devolvendo na rota do DEV grava no banco do DEV - e a mesma razao pela qual o
/// instalador do QAS recusa uma URL de retorno que nao termine em -qas120.
/// </summary>
public static class RotasRetornoSd
{
    public static readonly RotaRetornoSd Dev110 = new("DEV110", "/venda");
    public static readonly RotaRetornoSd Qas120 = new("QAS120", "/venda-qas120");

    /// <summary>
    /// QAS130. O caminho segue o do QAS120 - o nginx traduz os tres para o mesmo caminho canonico
    /// no receptor de cada ambiente.
    ///
    /// AQUI A COMPARACAO EXATA PASSOU A VALER MAIS. "/venda-qas120" e "/venda-qas130" diferem por
    /// um digito, e os dois ambientes compartilham a origem do SAP: um protocolo do QAS130 que
    /// devolva na rota do QAS120 grava a pesagem no banco do outro, com credencial valida e sem
    /// erro nenhum. E por isso que <see cref="Motivo"/> compara byte a byte e nao por prefixo.
    /// </summary>
    public static readonly RotaRetornoSd Qas130 = new("QAS130", "/venda-qas130");

    /// <summary>
    /// QAS110. O caminho e a FORMA LONGA, e essa assimetria com o QAS120 e o QAS130 e deliberada.
    ///
    /// O instalador de rotas cria as DUAS formas de cada ambiente: a curta, na raiz
    /// (/venda-&lt;suf&gt;), e a longa, sob o caminho canonico do Guardian
    /// (/api/guardian/set26/callback/venda-&lt;suf&gt;). As duas chegam ao mesmo receptor. O que decide
    /// qual vale aqui NAO e simetria: e a URL que o operador ja combinou com o Guardian em
    /// 26/11/2026, porque e ela que o Guardian vai chamar.
    ///
    /// Esta guarda compara o caminho BYTE A BYTE (ver <see cref="Motivo"/>). Registrar a curta
    /// enquanto o Guardian chama a longa faria todo protocolo do QAS110 nascer bloqueado, com
    /// SD_RETORNO_ROTA_DE_OUTRO_AMBIENTE - um codigo que fala de "outro ambiente" sobre uma rota
    /// que e deste. Entao a lista segue o que esta combinado la fora, e nao o padrao de dentro.
    /// </summary>
    public static readonly RotaRetornoSd Qas110 =
        new("QAS110", "/api/guardian/set26/callback/venda-qas110");

    /// <summary>
    /// Producao, na forma LONGA que o QAS110 inaugurou. Este caminho e NOSSO - o do nginx da
    /// maquina de producao -, e nao do SAP: por isso ele pode ser definido antes de o par SAP
    /// existir. O que ainda falta e o Guardian apontar para ele, e o guarda compara o caminho byte
    /// a byte, entao se o combinado com o Guardian for outro, e ESTA linha que muda.
    /// </summary>
    public static readonly RotaRetornoSd Prd =
        new("PRD", "/api/guardian/set26/callback/venda-prd");

    public static readonly RotaRetornoSd[] Aprovadas = [Dev110, Qas120, Qas130, Qas110, Prd];

    public static RotaRetornoSd? PorAmbiente(string? nome)
        => nome is null ? null
            : Array.Find(Aprovadas, r => string.Equals(r.Ambiente, nome.Trim(), StringComparison.OrdinalIgnoreCase));

    /// <summary>
    /// O motivo pelo qual esta URL NAO serve de rota de retorno deste ambiente, ou nulo quando
    /// serve.
    ///
    /// Devolve motivo em vez de lancar para o chamador escolher o tipo de excecao: no desktop uma
    /// linha bloqueada tem de sair por <c>ProtocoloSdBloqueadoException</c>, que a previa mostra e
    /// o automatico pula, e nao por uma excecao que ninguem pega.
    ///
    /// ACEITA http e https, igual a <c>MapeadorProtocoloSd.Montar</c>. A regra era https e mudou
    /// em 07/11/2026, por decisao do operador: a rota de retorno real e o nginx INTERNO da VM,
    /// que nao tem TLS, e o callback do ACM ja aceitava http no mesmo ingresso. Com a regra
    /// antiga nenhum protocolo do QAS nascia.
    /// </summary>
    public static string? Motivo(string? url, string? ambiente)
    {
        var rota = PorAmbiente(ambiente);
        if (rota is null) return "SD_RETORNO_AMBIENTE_NAO_APROVADO";
        if (string.IsNullOrWhiteSpace(url)) return "SD_RETORNO_AUSENTE";
        if (!Uri.TryCreate(url, UriKind.Absolute, out var uri)) return "SD_RETORNO_NAO_ABSOLUTA";
        // http e https, igual ao MapeadorProtocoloSd desde 07/11/2026: a rota real e o nginx
        // interno da VM, que nao tem TLS, e o callback do ACM ja aceita http no mesmo ingresso.
        if (uri.Scheme is not ("http" or "https")) return "SD_RETORNO_ESQUEMA_INVALIDO";
        // http SO para a rede interna, igual a restricao do banco. Fora dela seria dado de
        // pesagem atravessando a rede em texto claro, e o insert falharia na reserva.
        if (uri.Scheme == "http" && !EhHttpDaRedeInterna(uri)) return "SD_RETORNO_HTTP_EXTERNO";
        // Credencial embutida, query e fragmento nao pertencem a uma rota de callback: o Guardian
        // guarda esta string e a chama depois, e o que estiver nela sai do nosso controle.
        if (uri.UserInfo.Length != 0) return "SD_RETORNO_COM_CREDENCIAL";
        if (uri.Query.Length != 0 || uri.Fragment.Length != 0) return "SD_RETORNO_COM_QUERY";
        // Caminho EXATO, comparado byte a byte: caminho no nginx e sensivel a caixa, e /Venda nao
        // e /venda. Tambem recusa /venda-qas120 num processo do DEV e vice-versa, que e o ponto.
        if (!string.Equals(uri.AbsolutePath.TrimEnd('/'), rota.Caminho, StringComparison.Ordinal))
            return "SD_RETORNO_ROTA_DE_OUTRO_AMBIENTE";
        return null;
    }

    /// <summary>
    /// Se esta URL, sendo http, aponta para um endereco da REDE INTERNA - unico caso em que texto
    /// claro e aceito.
    ///
    /// A regra e a MESMA da restricao ck_protocolo_sd_ordem_venda_url_retorno no banco, e isso nao
    /// e coincidencia: em 07/11/2026 o codigo foi afrouxado para aceitar http e o banco NAO, e o
    /// motor do QAS120 passou o dia reservando e falhando com 23514 sem dizer o motivo. Duas
    /// guardas sobre o mesmo valor tem de concordar; quando discordam, a mais estrita decide em
    /// silencio. Se alterar uma, altere a outra.
    ///
    /// Exige ENDERECO LITERAL, e nao nome: "http://192.168.1.1.exemplo.com" e um host publico que
    /// so se parece com endereco privado, e um prefixo textual o aceitaria.
    /// </summary>
    public static bool EhHttpDaRedeInterna(Uri uri)
    {
        ArgumentNullException.ThrowIfNull(uri);
        if (uri.HostNameType != UriHostNameType.IPv4) return false;
        var o = uri.Host.Split('.');
        if (o.Length != 4 || !byte.TryParse(o[0], out var a) || !byte.TryParse(o[1], out var b))
            return false;
        // 127/8 (laco), 10/8, 192.168/16 e 172.16/12 - RFC 1918 mais o laco.
        return a == 127 || a == 10 || (a == 192 && b == 168) || (a == 172 && b >= 16 && b <= 31);
    }

    /// <summary>Se esta URL e a rota de retorno aprovada deste ambiente.</summary>
    public static bool EhAprovada(string? url, string? ambiente) => Motivo(url, ambiente) is null;

    /// <summary>
    /// Explica um motivo em texto, para a mensagem que o operador le na tela.
    /// </summary>
    public static string Explicar(string motivo, string? ambiente)
    {
        var rota = PorAmbiente(ambiente);
        var esperado = rota is null ? "a rota do ambiente" : $"\"{rota.Caminho}\"";
        return motivo switch
        {
            "SD_RETORNO_AMBIENTE_NAO_APROVADO" =>
                "O ambiente deste processo nao esta entre os aprovados, entao nao da para saber qual rota de retorno vale.",
            "SD_RETORNO_AUSENTE" =>
                $"Falta a rota de retorno no perfil. Sem ela o Guardian nao sabe onde devolver a pesagem; o caminho deste ambiente e {esperado}.",
            "SD_RETORNO_NAO_ABSOLUTA" => "A rota de retorno precisa ser uma URL absoluta.",
            "SD_RETORNO_ESQUEMA_INVALIDO" =>
                "A rota de retorno precisa ser http ou https. O ingresso interno da VM nao tem TLS, e por isso http e aceito desde 07/11/2026 - mas o esquema tem de ser um dos dois.",
            "SD_RETORNO_HTTP_EXTERNO" =>
                "http e aceito apenas para endereco da rede interna (10/8, 172.16/12, 192.168/16 ou laco). Fora dela a pesagem atravessaria a rede em texto claro, e o banco recusa a gravacao pela mesma regra.",
            "SD_RETORNO_COM_CREDENCIAL" => "A rota de retorno nao pode levar credencial embutida.",
            "SD_RETORNO_COM_QUERY" => "A rota de retorno nao pode ter query nem fragmento.",
            "SD_RETORNO_ROTA_DE_OUTRO_AMBIENTE" =>
                $"A rota de retorno nao e a deste ambiente: o caminho esperado e {esperado}. Devolver na rota do outro ambiente grava no banco dele.",
            _ => motivo
        };
    }
}
