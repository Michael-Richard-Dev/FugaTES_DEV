namespace FugaTES.Aplicacao.Servicos.Mvp;

// Approval references are supplied by the operational owner, never inferred from a code or example.
public sealed record AcmR104RestBinding(Guid IntegracaoId,long VersaoH4,string NumeroContratoSap,string Fingerprint,
    string CodigoTransportadora,string CodigoFluxo,string FonteTransportadora,string FonteFluxo);

public sealed record AcmR104CallbackBinding(string Environment,string Url,string SourceCidr,
    bool SourceAllowlistVerified,bool PreCadastroReturnRouteBindingVerified,string EvidenceReference);

public static class AcmR104CallbackPolicy
{
    public const string InternalHmlUrl="http://192.168.17.40/api/guardian/set26/callback/recebimento";

    /// <summary>
    /// A rota de retorno do ACM no ambiente QAS120, aprovada pelo operador em 06/11/2026 junto com
    /// o par de rotas /recebimento-qas120 e /venda-qas120.
    ///
    /// E o MESMO Guardian e o MESMO host interno: o que muda e so o caminho, porque os dois
    /// ambientes do FugaTES atendem na mesma maquina e o nginx usa correspondencia exata.
    ///
    /// O SUFIXO E "-qas120", E ISSO NAO E ESTILO. Ate 07/11/2026 esta constante dizia
    /// "/api/guardian/set26/callback/recebimento-qas", caminho que o nginx da VM NAO expoe: as
    /// rotas instaladas sao /venda-qas120, /recebimento-qas120 e /contratos-sap-qas120, e todas as
    /// locations sao de correspondencia EXATA. O contrato 0000000003 nasceu declarando o caminho
    /// inexistente, e a pesagem dele teria batido em 404 - o Guardian reenviando para sempre.
    /// Nao deu em cruzamento com o DEV110 por sorte: a location do DEV tambem e exata, entao nada
    /// engoliu o caminho errado.
    ///
    /// O DEV110 usa o caminho CANONICO direto (ha location exata para ele); o QAS usa o sufixo,
    /// que o nginx traduz para o mesmo canonico no receptor do QAS. A assimetria e do nginx, nao
    /// nossa - e por isso ela tem de ser lida de la, e nao deduzida daqui.
    /// </summary>
    public const string InternalHmlUrlQas="http://192.168.17.40/recebimento-qas120";

    /// <summary>
    /// A rota de retorno do ACM no ambiente QAS130, autorizada pelo operador em 09/11/2026.
    ///
    /// Mesmo host, mesma rede interna sem TLS e o MESMO Guardian das outras duas: o que muda e so
    /// o caminho, que o nginx passa a expor junto com /venda-qas130 e /contratos-sap-qas130.
    ///
    /// O NOME DA CONSTANTE E ASSIMETRICO de proposito. A do QAS120 se chama "InternalHmlUrlQas",
    /// sem numero, de quando havia um ambiente de qualidade so; renomea-la mexeria em perfis e
    /// testes que a citam, sem ganho. A assimetria fica dita aqui.
    /// </summary>
    public const string InternalHmlUrlQas130="http://192.168.17.40/recebimento-qas130";

    /// <summary>
    /// As UNICAS URLs em HTTP puro que esta politica aceita. Tres desde 09/11/2026; eram duas, e
    /// antes disso uma.
    ///
    /// Acrescentar uma quarta e uma decisao do operador, nao um ajuste: cada entrada aqui e uma
    /// excecao a regra de que retorno so vai por HTTPS, e ela existe porque o Guardian nao alcanca
    /// esta maquina por TLS. As condicoes do binding valem igual para todas.
    ///
    /// O CONTROLE E UM TESTE QUE FIXA A QUANTIDADE, e ele reprovou quando esta terceira entrou -
    /// que e exatamente o que se espera dele. Quem acrescentar a quarta vai ter de ir la dizer por
    /// que, com o nome de quem autorizou.
    /// </summary>
    /// <summary>
    /// A rota de retorno do ACM no ambiente QAS110, autorizada pelo operador em 26/11/2026 - ela e
    /// a que ele combinou com o Guardian naquela data.
    ///
    /// E A FORMA LONGA, e nao a curta dos outros dois QAS: o instalador de rotas cria as duas, e
    /// quem decide qual vale e quem chama. Mesma escolha, pela mesma razao, de
    /// RotasRetornoSd.Qas110 - as duas tem de dizer a mesma coisa sobre este ambiente.
    /// </summary>
    public const string InternalHmlUrlQas110="http://192.168.17.40/api/guardian/set26/callback/recebimento-qas110";

    public static readonly string[] UrlsHttpAprovadas=[InternalHmlUrl,InternalHmlUrlQas,InternalHmlUrlQas130,InternalHmlUrlQas110];

    public static bool Validar(string url,bool approved,AcmR104CallbackBinding? binding)
    {
        if(!approved || !Uri.TryCreate(url,UriKind.Absolute,out var uri) || !string.IsNullOrEmpty(uri.UserInfo))return false;
        if(uri.Scheme=="https")return true;
        // A documented weighing endpoint is not proof that it is the Cloud Prix return route.
        // No other HTTP host/port/path/query/fragment or environment is authorized by this exception.
        //
        // RISCO QUE ESTA EXCECAO NAO COBRE, e que o deploy precisa cobrir: as duas URLs tem o
        // mesmo Environment ("HML", que descreve o GUARDIAN, nao a gente) e o mesmo CIDR. Um
        // servico de QAS configurado com a URL de DEV passaria por aqui, e as pesagens dele iriam
        // para o banco do DEV. Quem amarra a URL ao ambiente do processo e quem publica o
        // servico, porque e la que a origem SAP e a rota de retorno sao definidas juntas.
        return Array.Exists(UrlsHttpAprovadas,aprovada=>url==aprovada) &&
            binding is {Environment:"HML",SourceCidr:"192.168.17.91/32",
            SourceAllowlistVerified:true,PreCadastroReturnRouteBindingVerified:true} && binding.Url==url &&
            !string.IsNullOrWhiteSpace(binding.EvidenceReference);
    }
}
