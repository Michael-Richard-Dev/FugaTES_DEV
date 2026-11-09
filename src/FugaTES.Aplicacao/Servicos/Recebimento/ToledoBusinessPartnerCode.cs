namespace FugaTES.Aplicacao.Servicos.Recebimento;

// A SAP BP is a CHAR(10) identifier, not an integer. Keep its wire representation exact.
// Numeric keys retain the established equivalence of leading zeros for lookup/cache only;
// an alphanumeric key never receives numeric padding, trimming or case conversion.
public static class ToledoBusinessPartnerCode
{
 public static bool IsValid(string? value)=>value is {Length:>0 and <=10}&&char.IsAsciiLetterOrDigit(value[0])&&
  value.All(c=>char.IsAsciiLetterOrDigit(c)||c is '.' or '-' or '_')&&!PareceNumeroEmOutraForma(value);

 // CODIGO NAO PODE PARECER NUMERO EM OUTRA FORMA: ou e so digitos ("0020000104"), ou nao pode
 // ser interpretavel como numero. "7e6" tem forma de codigo e e 7.000.000 para qualquer parser -
 // um teste de 2026 ja barrava esse valor no Material, e a varredura de 09/11/2026 quase o
 // deixou passar aqui, na outra copia da regra. "FU000002", "000ABC" e "MAT-TEST.01" passam,
 // porque nenhum deles e numero em forma nenhuma.
 private static bool PareceNumeroEmOutraForma(string value)
  =>!value.All(char.IsAsciiDigit)&&
    double.TryParse(value,System.Globalization.NumberStyles.Float,
     System.Globalization.CultureInfo.InvariantCulture,out _);
 public static string? Key(string? value)=>!IsValid(value)?null:
  value!.All(char.IsAsciiDigit)?value.TrimStart('0'):value;
 public static bool HasIdentity(string? value)=>Key(value) is {Length:>0};
}
