/// Money put INTO the business that is not earned by it: the owner's
/// capital, a partner's investment, a loan. It raises the account's balance
/// like any deposit, but it is not operating income and never profit
/// (accounting audit, owner 25-12).
///
/// A deposit carries no category column (only expenses do), so the source
/// chosen in «إضافة دخل» travels in the movement's description, in front:
/// `رأس مال — …`. Records saved before this rule are read the same way.
const fundingDepositSources = ['رأس مال', 'استثمار', 'تمويل'];

final _hamza = RegExp('[أإآ]');
String _plain(String text) =>
    text.trim().replaceAll(_hamza, 'ا').replaceAll(RegExp(r'\s+'), ' ');

const _labels = ['راس مال', 'راس المال', 'استثمار', 'تمويل'];

/// True when [description] is a deposit of capital, investment or financing:
/// the source alone, or the source followed by « — » / « - » and a note.
bool isFundingDeposit(String? description) {
  if (description == null) return false;
  final text = _plain(description);
  if (text.isEmpty) return false;
  for (final label in _labels) {
    if (text == label) return true;
    if (!text.startsWith(label)) continue;
    final rest = text.substring(label.length).trimLeft();
    if (rest.startsWith('—') || rest.startsWith('–') || rest.startsWith('-') || rest.startsWith(':')) {
      return true;
    }
  }
  return false;
}

/// The description saved for a deposit whose [source] was chosen with a
/// typed [note]: a funding source stays in front of the note so the reports
/// still know it; any other source keeps the note exactly as typed. Null
/// when there is no note (the caller writes its usual «source — دخل»).
String? fundingDepositNote(String source, String note) {
  final typed = note.trim();
  if (typed.isEmpty) return null;
  if (!fundingDepositSources.contains(source)) return typed;
  return isFundingDeposit(typed) ? typed : '$source — $typed';
}
