namespace FugaTES.Aplicacao.Servicos.Recebimento;

// A SAP BP is a CHAR(10) identifier, not an integer. Keep its wire representation exact.
// Numeric keys retain the established equivalence of leading zeros for lookup/cache only;
// an alphanumeric key never receives numeric padding, trimming or case conversion.
public static class ToledoBusinessPartnerCode
{
 public static bool IsValid(string? value)=>value is {Length:>0 and <=10}&&char.IsAsciiLetterOrDigit(value[0])&&
  value.All(c=>char.IsAsciiLetterOrDigit(c)||c is '.' or '-' or '_');
 public static string? Key(string? value)=>!IsValid(value)?null:
  value!.All(char.IsAsciiDigit)?value.TrimStart('0'):value;
 public static bool HasIdentity(string? value)=>Key(value) is {Length:>0};
}
