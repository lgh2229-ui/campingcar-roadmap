/// Fixed Naver Pay voucher denominations. Server RPC independently validates.
const List<int> npayExchangeAmounts = [2000, 5000, 10000];
bool canExchangeNpay(int amount,int available) =>
    npayExchangeAmounts.contains(amount) && available >= amount;
