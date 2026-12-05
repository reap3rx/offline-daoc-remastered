using System;
using System.Collections;
using System.Collections.Generic;
using System.Threading.Tasks;
using DOL.Database;
using DOL.GS.PacketHandler;

namespace DOL.GS
{
    /// <summary>
    /// This class represents a full player inventory
    /// and contains functions that can be used to
    /// add and remove items from the player
    /// </summary>
    public class GamePlayerInventory : GameLivingInventory
    {
        private static readonly Logging.Logger Log = Logging.LoggerManager.Create(System.Reflection.MethodBase.GetCurrentMethod().DeclaringType);

        #region Constructor/Declaration/LoadDatabase/SaveDatabase

        /// <summary>
        /// Holds the player that owns
        /// this inventory
        /// </summary>
        protected readonly GamePlayer m_player;

        /// <summary>
        /// Constructs a new empty inventory for player
        /// </summary>
        /// <param name="player">GamePlayer to create the inventory for</param>
        public GamePlayerInventory(GamePlayer player)
        {
            m_player = player;
        }

        public override bool LoadFromDatabase(string inventoryId)
        {
            var items = GameLoopAsyncHelper.GetResult(StartLoadFromDatabaseTask(inventoryId));
            return LoadInventory(inventoryId, items);
        }

        public override Task<IList> StartLoadFromDatabaseTask(string inventoryId)
        {
            // We only want to cache items in the players personal inventory and personal vault.
            // If we cache ALL items them all vault code must make sure to update cache, which is not ideal
            // in addition, a player with a housing vault may still have an item in cache that may have been
            // removed by another player with the appropriate house permission.

            WhereClause whereClause = DB.Column("SlotPosition").IsLessOrEqualTo((int) eInventorySlot.LastVault).Or(DB.Column("SlotPosition").IsGreaterOrEqualTo(500).And(DB.Column("SlotPosition").IsLessThan(600)))
                .Or(DB.Column("SlotPosition").IsGreaterOrEqualTo((int) eInventorySlot.FirstBackpackExtra).And(DB.Column("SlotPosition").IsLessOrEqualTo((int) eInventorySlot.LastBackpackExtra)));   // the bought backpack places
            return DOLDB<DbInventoryItem>.SelectObjectsAsync(DB.Column("OwnerID").IsEqualTo(inventoryId).And(whereClause)).ContinueWith(task => task.Result as IList);
        }

        public override bool LoadInventory(string inventoryId, IList items)
        {
            lock (Lock)
            {
                try
                {
                    m_items.Clear();

                    foreach (DbInventoryItem item in items)
                    {
                        try
                        {
                            eInventorySlot itemSlot = (eInventorySlot) item.SlotPosition;

                            if (item.CanUseEvery > 0)
                                item.SetCooldown();

                            if (GetValidInventorySlot((eInventorySlot) item.SlotPosition) is eInventorySlot.Invalid)
                            {
                                if (Log.IsErrorEnabled)
                                    Log.Error($"Tried to load an item in invalid slot, ignored. Item id={item.ObjectId}");

                                continue;
                            }

                            if (m_items.ContainsKey(itemSlot))
                            {
                                if (Log.IsErrorEnabled)
                                    Log.Error($"Error loading {m_player.Name}'s ({inventoryId}) inventory!\nDuplicate item {item.Name} found in slot {itemSlot}; Skipping!");

                                continue;
                            }

                            // a one-off whose template was never saved: made again (LostUniqueStandIn)
                            LostUniqueStandIn.Mend(m_player, item);

                            // Depending on whether or not the item is an artifact we will
                            // create different types of inventory items. That way we can speed
                            // up item type checks and implement item delve information in
                            // a natural way, i.e. through inheritance.
                            GameInventoryItem playerItem = GameInventoryItem.Create(item);

                            // Since the `DbInventoryItem` has just been loaded and we had to recreate one because of poo poo design, we need to take a new snapshot.
                            // The snapshot is used to ensure we're not saving every column on the next save.
                            playerItem.TakeSnapshot();

                            if (!playerItem.CheckValid(m_player))
                            {
                                if (Log.IsErrorEnabled)
                                    Log.ErrorFormat($"Item '{item.Name}', ClassType '{item.ClassType}' failed valid test for player '{m_player.Name}'!");

                                continue;
                            }

                            m_items.Add(itemSlot, playerItem);
                        }
                        catch (Exception ex)
                        {
                            if (Log.IsErrorEnabled)
                                Log.Error($"Error loading player inventory ({inventoryId}), Inventory_ID: {item.ObjectId} ({item.ITemplate_Id ?? ""}, {item.UTemplate_Id ?? ""}), slot: {item.SlotPosition}", ex);
                        }
                    }

                    foreach (eInventorySlot slot in EQUIP_SLOTS)
                    {
                        if (slot is >= eInventorySlot.RightHandWeapon and <= eInventorySlot.DistanceWeapon)
                            continue;

                        if (m_items.TryGetValue(slot, out DbInventoryItem item))
                            m_player.OnItemEquipped(item, slot);
                    }

                    UpdateInventoryWeight();
                    return true;
                }
                catch (Exception e)
                {
                    if (Log.IsErrorEnabled)
                        Log.Error($"Error loading player inventory ({inventoryId}). Load aborted!", e);

                    return false;
                }
            }
        }

        public override bool SaveIntoDatabase(string inventoryID)
        {
            List<DbInventoryItem> itemsToDelete = new();
            List<DbInventoryItem> itemsToUpdate = new();
            List<DbInventoryItem> itemsToAdd = new();

            lock (Lock)
            {
                // Collect items to be deleted.
                foreach (DbInventoryItem item in _itemsAwaitingDeletion)
                {
                    bool canPersist = item is not GameInventoryItem gameItem || gameItem.CanPersist;

                    if (canPersist)
                        itemsToDelete.Add(item);
                }

                _itemsAwaitingDeletion.Clear();

                // Collect items to be updated or added.
                foreach (var pair in m_items)
                {
                    DbInventoryItem item = pair.Value;

                    if (item == null)
                        continue;

                    bool canPersist = item is not GameInventoryItem gameItem || gameItem.CanPersist;

                    if (!canPersist)
                        continue;

                    int slot = (int) pair.Key;

                    if (item.SlotPosition != slot)
                    {
                        if (Log.IsErrorEnabled)
                            Log.Error($"Item's slot doesn't match. Changing it to InventorySlot. (SlotPosition: {item.SlotPosition}) (InventorySlot: {slot}) (ObjectId: {item.ObjectId}");

                        item.SlotPosition = slot;
                    }

                    if (GetValidInventorySlot((eInventorySlot) item.SlotPosition) is eInventorySlot.Invalid)
                    {
                        if (Log.IsErrorEnabled)
                            Log.Error($"Item's slot position is invalid. (SlotPosition: {item.SlotPosition}) (ObjectId: {item.ObjectId})");

                        continue;
                    }

                    if (item.OwnerID != m_player.InternalID)
                    {
                        if (Log.IsErrorEnabled)
                            Log.Error($"Item's owner ID doesn't equal inventory owner's ID. (ItemOwner: {item.OwnerID}) (InventoryOwner: {m_player.InternalID}) (ObjectId: {item.ObjectId}");

                        continue;
                    }

                    // a one-off in your inventory is always written with it (owner 2026-11-14: rolled armour came
                    // back blank after a restart - its template was never allowed into the database)
                    if (item.Template is DbItemUnique unique && !unique.IsPersisted && !unique.AllowAdd)
                        unique.AllowAdd = true;

                    if (item.IsStackable && item.Count == 0) // Failsafe in case count wasn't properly tracked.
                        itemsToDelete.Add(item);
                    else if (item.IsPersisted)
                        itemsToUpdate.Add(item);
                    else
                        itemsToAdd.Add(item);
                }
            }

            if (itemsToDelete.Count > 0)
            {
                try
                {
                    GameServer.Database.DeleteObject(itemsToDelete);
                }
                catch (Exception e)
                {
                    if (Log.IsErrorEnabled)
                        Log.Error($"Error during batch deleting items. (Item count: {itemsToDelete.Count}) (Player: {m_player})", e);
                }
            }

            if (itemsToUpdate.Count > 0)
            {
                try
                {
                    GameServer.Database.SaveObject(itemsToUpdate);
                }
                catch (Exception e)
                {
                    if (Log.IsErrorEnabled)
                        Log.Error($"Error during batch saving (updating) items. (Item count: {itemsToUpdate.Count}) (Player: {m_player})", e);
                }
            }

            if (itemsToAdd.Count > 0)
            {
                try
                {
                    GameServer.Database.AddObject(itemsToAdd);
                }
                catch (Exception e)
                {
                    if (Log.IsErrorEnabled)
                        Log.Error($"Error during batch adding (inserting) items. (Item count: {itemsToAdd.Count}) (Player: {m_player})", e);
                }
            }

            return true;
        }

        #endregion Constructor/Declaration/LoadDatabase/SaveDatabase

        #region Add/Remove

        public override bool AddItem(eInventorySlot slot, DbInventoryItem item)
        {
            return AddItem(slot, item, true);
        }

        public override bool AddItemWithoutDbAddition(eInventorySlot slot, DbInventoryItem item)
        {
            return AddItem(slot, item, false);
        }

        private bool AddItem(eInventorySlot slot, DbInventoryItem item, bool markForAddition)
        {
            if (!base.AddItem(slot, item))
                return false;

            item.OwnerID = m_player.InternalID;

            if (markForAddition)
            {
                bool canPersist = true;

                if (item is GameInventoryItem gameItem)
                    canPersist = gameItem.CanPersist;

                if (canPersist)
                {
                    for (int i = _itemsAwaitingDeletion.Count - 1; i >= 0; i--)
                    {
                        DbInventoryItem _itemAwaitingDeletion = _itemsAwaitingDeletion[i];

                        if (_itemAwaitingDeletion == item)
                        {
                            _itemsAwaitingDeletion.SwapRemoveAt(i);
                            break;
                        }
                    }
                }
            }

            if (IsEquippedSlot((eInventorySlot) item.SlotPosition))
                m_player.OnItemEquipped(item, eInventorySlot.Invalid);

            (item as IGameInventoryItem)?.OnReceive(m_player);
            return true;
        }

        public override bool RemoveItem(DbInventoryItem item)
        {
            return RemoveItem(item, true);
        }

        public override bool RemoveItemWithoutDbDeletion(DbInventoryItem item)
        {
            return RemoveItem(item, false);
        }

        private bool RemoveItem(DbInventoryItem item, bool markForDeletion)
        {
            if (item == null)
                return false;

            if (item.OwnerID != m_player.InternalID)
            {
                if (Log.IsErrorEnabled)
                    Log.Error($"{m_player.Name} tried to remove item with wrong owner ({item})\n{Environment.StackTrace}");

                return false;
            }

            eInventorySlot oldSlot = (eInventorySlot) item.SlotPosition;

            if (!base.RemoveItem(item))
                return false;

            if (markForDeletion)
            {
                bool canPersist = true;

                if (item is GameInventoryItem gameItem)
                    canPersist = gameItem.CanPersist;

                // Only add the item to our items awaiting deletion list if it was actually added to the database.
                if (canPersist && item.IsPersisted)
                    _itemsAwaitingDeletion.Add(item);
            }

            m_player.TradeWindow?.RemoveItemToTrade(item);

            // Check if it's a quiver first, since `IsEquippedSlot` would return true.
            if (oldSlot is >= eInventorySlot.FirstQuiver and <= eInventorySlot.FourthQuiver)
                m_player.SwitchQuiver(eActiveQuiverSlot.None, true);
            else if (IsEquippedSlot(oldSlot))
                m_player.OnItemUnequipped(item, oldSlot);

            (item as IGameInventoryItem)?.OnLose(m_player);
            return true;
        }

        public override bool AddCountToStack(DbInventoryItem item, int count)
        {
            if (item != null && item.OwnerID != m_player.InternalID)
            {
                if (Log.IsErrorEnabled)
                    Log.Error("Item owner not equals inventory owner.\n" + Environment.StackTrace);

                return false;
            }

            return base.AddCountToStack(item, count);
        }

        public override bool RemoveCountFromStack(DbInventoryItem item, int count)
        {
            if (item != null && item.OwnerID != m_player.InternalID)
            {
                if (Log.IsErrorEnabled)
                    Log.Error("Item owner not equals inventory owner.\n" + Environment.StackTrace);

                return false;
            }

            return base.RemoveCountFromStack(item, count);
        }

        #endregion Add/Remove

        #region Get Inventory Informations

        /// <summary>
        /// Check if the slot is valid in this inventory
        /// </summary>
        /// <param name="slot">SlotPosition to check</param>
        /// <returns>the slot if it's valid or eInventorySlot.Invalid if not</returns>
        /// <summary>The backpack's bought places (Backpack.cs) come right after its 40th in any range that takes in the whole backpack.</summary>
        protected override IEnumerable<eInventorySlot> RangeSlots(eInventorySlot minSlot, eInventorySlot maxSlot) =>
            Backpack.Range(minSlot, maxSlot, Backpack.Unlocked(m_player));

        protected override eInventorySlot GetValidInventorySlot(eInventorySlot slot)
        {
            switch (slot)
            {
                case eInventorySlot.LastEmptyQuiver:
                    slot = FindLastEmptySlot(eInventorySlot.FirstQuiver, eInventorySlot.FourthQuiver);
                    break;
                case eInventorySlot.FirstEmptyQuiver:
                    slot = FindFirstEmptySlot(eInventorySlot.FirstQuiver, eInventorySlot.FourthQuiver);
                    break;
                case eInventorySlot.LastEmptyVault:
                    slot = FindLastEmptySlot(eInventorySlot.FirstVault, eInventorySlot.LastVault);
                    break;
                case eInventorySlot.FirstEmptyVault:
                    slot = FindFirstEmptySlot(eInventorySlot.FirstVault, eInventorySlot.LastVault);
                    break;
                case eInventorySlot.LastEmptyBackpack:
                    slot = FindLastEmptySlot(eInventorySlot.FirstBackpack, eInventorySlot.LastBackpack);
                    break;
                case eInventorySlot.FirstEmptyBackpack:
                    slot = FindFirstEmptySlot(eInventorySlot.FirstBackpack, eInventorySlot.LastBackpack);
                    break;
                    // INVENTAIRE DES CHEVAUX
                case eInventorySlot.LastEmptyBagHorse:
                    slot = FindLastEmptySlot(eInventorySlot.FirstBagHorse, eInventorySlot.LastBagHorse);
                    break;
                case eInventorySlot.FirstEmptyBagHorse:
                    slot = FindFirstEmptySlot(eInventorySlot.FirstBagHorse, eInventorySlot.LastBagHorse);
                    break;
            }

            if (Backpack.IsSlot(m_player, slot)            // the 40 and the places bought (Backpack.cs)
                //				|| ( slot >= eInventorySlot.Mithril && slot <= eInventorySlot.Copper ) // can't place items in money slots, is it?
                || (slot >= eInventorySlot.HorseArmor && slot <= eInventorySlot.Horse)
                || (slot >= eInventorySlot.FirstVault && slot <= eInventorySlot.LastVault)
                || (slot >= eInventorySlot.HouseVault_First && slot <= eInventorySlot.HouseVault_Last)
                || (slot >= eInventorySlot.Consignment_First && slot <= eInventorySlot.Consignment_Last)
                || (slot == eInventorySlot.Mythical)
                // INVENTAIRE DES CHEVAUX
                || (slot >= eInventorySlot.FirstBagHorse && slot <= eInventorySlot.LastBagHorse))
                return slot;


            return base.GetValidInventorySlot(slot);
        }

        #endregion Get Inventory Informations

        #region Move Item

        public override bool MoveItem(eInventorySlot fromSlot, eInventorySlot toSlot, int itemCount)
        {
            if (!CheckPlayerState())
                return false;

            DbInventoryItem fromItem;
            DbInventoryItem toItem;
            bool moved;

            lock (Lock)
            {
                if (!GetValidInventorySlot(ref fromSlot) || !GetValidInventorySlot(ref toSlot))
                    return false;

                // Just change active weapon if placed in same slot.
                if (fromSlot == toSlot)
                {
                    switch (toSlot)
                    {
                        case eInventorySlot.RightHandWeapon:
                        case eInventorySlot.LeftHandWeapon:
                        {
                            m_player.SwitchWeapon(eActiveWeaponSlot.Standard);
                            return false;
                        }
                        case eInventorySlot.TwoHandWeapon:
                        {
                            m_player.SwitchWeapon(eActiveWeaponSlot.TwoHanded);
                            return false;
                        }
                        case eInventorySlot.DistanceWeapon:
                        {
                            m_player.SwitchWeapon(eActiveWeaponSlot.Distance);
                            return false;
                        }
                    }
                }

                m_items.TryGetValue(fromSlot, out fromItem);
                m_items.TryGetValue(toSlot, out toItem);

                if (fromItem == toItem || fromItem == null)
                {
                    m_player.Out.SendInventorySlotsUpdate(null);
                    return false;
                }

                if (!CheckHorseInventoryRestrictions(fromSlot, toSlot, fromItem, toItem))
                    return false;

                if (!CheckPoisonApplication(fromItem, toItem))
                    return false;

                if (!CheckItemsRestrictions(fromItem, toItem, fromSlot, toSlot))
                    return false;

                moved = base.MoveItem(fromSlot, toSlot, itemCount);
            }

            if (!moved)
                return false;

            OnItemMove(fromItem, toItem, fromSlot, toSlot);
            return true;
        }

        public override bool CheckItemsBeforeMovingFromOrToExternalInventory(DbInventoryItem fromItem, DbInventoryItem toItem, eInventorySlot externalSlot, eInventorySlot playerInventorySlot, int itemCount)
        {
            if (!CheckPlayerState())
                return false;

            lock (Lock)
            {
                if (!GetValidInventorySlot(ref playerInventorySlot))
                    return false;

                if (!CheckHorseInventoryRestrictions(externalSlot, playerInventorySlot, fromItem, toItem))
                    return false;

                if (!CheckPoisonApplication(fromItem, toItem))
                    return false;

                if (!CheckItemsRestrictions(fromItem, toItem, externalSlot, playerInventorySlot))
                    return false;
            }

            return true;
        }

        public override void OnItemMove(DbInventoryItem fromItem, DbInventoryItem toItem, eInventorySlot fromSlot, eInventorySlot toSlot)
        {
            CheckAttackStateChange(m_player, fromSlot, toSlot);
            CheckTradeWindow(m_player, fromItem, toItem);
            SwitchWeaponContextually(m_player, fromSlot, toSlot);

            static void CheckAttackStateChange(GamePlayer player, eInventorySlot fromSlot, eInventorySlot toSlot)
            {
                if (fromSlot is (>= eInventorySlot.RightHandWeapon and <= eInventorySlot.DistanceWeapon) or (>= eInventorySlot.FirstQuiver and <= eInventorySlot.FourthQuiver) ||
                    toSlot is (>= eInventorySlot.RightHandWeapon and <= eInventorySlot.DistanceWeapon) or (>= eInventorySlot.FirstQuiver and <= eInventorySlot.FourthQuiver))
                {
                    player.attackComponent.StopAttack();
                }
            }

            static void CheckTradeWindow(GamePlayer player, DbInventoryItem fromItem, DbInventoryItem toItem)
            {
                ITradeWindow window = player.TradeWindow;

                if (window != null)
                {
                    window.RemoveItemToTrade(toItem);
                    window.RemoveItemToTrade(fromItem);
                }
            }

            static void SwitchWeaponContextually(GamePlayer player, eInventorySlot fromSlot, eInventorySlot toSlot)
            {
                switch (toSlot)
                {
                    case eInventorySlot.RightHandWeapon:
                    {
                        player.SwitchWeapon(eActiveWeaponSlot.Standard);
                        break;
                    }
                    case eInventorySlot.TwoHandWeapon:
                    {
                        player.SwitchWeapon(eActiveWeaponSlot.TwoHanded);
                        break;
                    }
                    case eInventorySlot.DistanceWeapon:
                    {
                        player.SwitchWeapon(eActiveWeaponSlot.Distance);
                        break;
                    }
                    case eInventorySlot.LeftHandWeapon:
                    {
                        if (player.ActiveWeaponSlot is not eActiveWeaponSlot.Distance)
                            player.SwitchWeapon(player.ActiveWeaponSlot);
                        else
                            player.SwitchWeapon(eActiveWeaponSlot.Standard);

                        break;
                    }
                    case eInventorySlot.FirstQuiver:
                    {
                        player.SwitchQuiver(eActiveQuiverSlot.First, true);
                        break;
                    }
                    case eInventorySlot.SecondQuiver:
                    {
                        player.SwitchQuiver(eActiveQuiverSlot.Second, true);
                        break;
                    }
                    case eInventorySlot.ThirdQuiver:
                    {
                        player.SwitchQuiver(eActiveQuiverSlot.Third, true);
                        break;
                    }
                    case eInventorySlot.FourthQuiver:
                    {
                        player.SwitchQuiver(eActiveQuiverSlot.Fourth, true);
                        break;
                    }
                    default:
                    {
                        switch (fromSlot)
                        {
                            case eInventorySlot.RightHandWeapon:
                            {
                                if (player.ActiveWeaponSlot is eActiveWeaponSlot.Standard)
                                    player.SwitchWeapon(eActiveWeaponSlot.TwoHanded);

                                break;
                            }
                            case eInventorySlot.TwoHandWeapon:
                            {
                                if (player.ActiveWeaponSlot is eActiveWeaponSlot.TwoHanded)
                                    player.SwitchWeapon(eActiveWeaponSlot.Standard);

                                break;
                            }
                            case eInventorySlot.DistanceWeapon:
                            {
                                if (player.ActiveWeaponSlot is eActiveWeaponSlot.Distance)
                                    player.SwitchWeapon(eActiveWeaponSlot.Standard);

                                break;
                            }
                            case eInventorySlot.LeftHandWeapon:
                            {
                                if (player.ActiveWeaponSlot is eActiveWeaponSlot.TwoHanded or eActiveWeaponSlot.Standard)
                                    player.SwitchWeapon(player.ActiveWeaponSlot);

                                break;
                            }
                        }

                        if (fromSlot is >= eInventorySlot.FirstQuiver and <= eInventorySlot.FourthQuiver)
                            player.SwitchQuiver(eActiveQuiverSlot.None, true);

                        break;
                    }
                }
            }
        }

        private bool GetValidInventorySlot(ref eInventorySlot slot)
        {
            slot = GetValidInventorySlot(slot);

            if (slot != eInventorySlot.Invalid)
                return true;

            ChatUtil.SendDebugMessage(m_player, $"Invalid slot: {slot}.");
            m_player.Out.SendInventorySlotsUpdate(null);
            return false;
        }

        private bool CheckPlayerState()
        {
            if (m_player.IsAlive)
                return true;

            m_player.Out.SendMessage("You can't change your inventory when dead!", eChatType.CT_System, eChatLoc.CL_SystemWindow);
            m_player.Out.SendInventorySlotsUpdate(null);
            return false;
        }

        /// <summary>
        /// The saddlebag slots are the potion bag (PotionBag, owner 2026-10-27): what goes in must be a potion - the
        /// item moved in, and on a swap the bag's item that would come out to a bag slot too.
        /// </summary>
        private bool CheckHorseInventoryRestrictions(eInventorySlot fromSlot, eInventorySlot toSlot, DbInventoryItem fromItem, DbInventoryItem toItem)
        {
            bool toBag = PotionBag.IsBagSlot(toSlot);
            bool fromBag = PotionBag.IsBagSlot(fromSlot);

            if (!toBag && !fromBag)
                return true;

            if ((toBag && fromItem != null && !PotionBag.Fits(fromItem)) || (fromBag && toItem != null && !PotionBag.Fits(toItem)))
            {
                m_player.Out.SendMessage("Only potions go in the potion bag.", eChatType.CT_System, eChatLoc.CL_SystemWindow);
                m_player.Out.SendInventorySlotsUpdate(null);
                return false;
            }

            return true;
        }

        private bool CheckPoisonApplication(DbInventoryItem fromItem, DbInventoryItem toItem)
        {
            if (toItem == null || (eObjectType) fromItem.Object_Type != eObjectType.Poison || !GlobalConstants.IsWeapon(toItem.Object_Type))
                return true;

            m_player.ApplyPoison(fromItem, toItem);
            m_player.Out.SendInventorySlotsUpdate(null);
            return false;
        }

        private bool CheckItemsRestrictions(DbInventoryItem fromItem, DbInventoryItem toItem, eInventorySlot fromSlot, eInventorySlot toSlot)
        {
            if (CheckItemClassRestriction(fromItem, toSlot) &&
                CheckItemClassRestriction(toItem, fromSlot) &&
                CheckItemRealmRestriction(fromItem, toSlot) &&
                CheckItemRealmRestriction(toItem, fromSlot) &&
                CheckItemSlotRestriction(fromItem, toSlot) &&
                CheckItemSlotRestriction(toItem, fromSlot))
            {
                return true;
            }

            m_player.Out.SendInventorySlotsUpdate(null);
            return false;
        }

        private bool CheckItemRealmRestriction(DbInventoryItem item, eInventorySlot slot)
        {
            if (item == null || item.Realm <= 0 || (eRealm) item.Realm == m_player.Realm || m_player.Client.Account.PrivLevel > 1)
                return true;

            if (slot is > eInventorySlot.MaxEquipable or (>= eInventorySlot.FirstBackpack and <= eInventorySlot.LastBackpack) or eInventorySlot.HorseArmor or eInventorySlot.HorseBarding)
                return true;

            m_player.Out.SendMessage("You cannot equip an item from another realm!", eChatType.CT_System, eChatLoc.CL_SystemWindow);
            return false;
        }

        private bool CheckItemClassRestriction(DbInventoryItem item, eInventorySlot slot)
        {
            if (item == null || string.IsNullOrEmpty(item.AllowedClasses) || m_player.Client.Account.PrivLevel > 1)
                return true;

            if (slot is > eInventorySlot.MaxEquipable or (>= eInventorySlot.FirstBackpack and <= eInventorySlot.LastBackpack))
                return true;

            foreach (string allowed in Util.SplitCSV(item.AllowedClasses, true))
            {
                if (m_player.CharacterClass.ID == int.Parse(allowed))
                    return true;
            }

            m_player.Out.SendMessage("Your class cannot use this item!", eChatType.CT_System, eChatLoc.CL_SystemWindow);
            return false;
        }

        private bool CheckItemSlotRestriction(DbInventoryItem item, eInventorySlot slot)
        {
            if (item == null)
                return true;

            switch (slot)
            {
                case eInventorySlot.Mythical:
                {
                    if ((eInventorySlot) item.Item_Type is not eInventorySlot.Mythical)
                    {
                        m_player.Out.SendMessage($"{item.GetName(0, true)} can't go there!", eChatType.CT_System, eChatLoc.CL_SystemWindow);
                        return false;
                    }

                    if (item.Type_Damage > m_player.ChampionLevel)
                    {
                        m_player.Out.SendMessage($"You can't use {item.GetName(0, true)}, you should increase your champion level.", eChatType.CT_System, eChatLoc.CL_SystemWindow);
                        return false;
                    }

                    break;
                }
                case eInventorySlot.HorseBarding:
                {
                    if ((eInventorySlot) item.Item_Type is not eInventorySlot.HorseBarding)
                    {
                        m_player.Out.SendMessage($"You can't put {item.GetName(0, true)} in your active barding slot!", eChatType.CT_System, eChatLoc.CL_SystemWindow);
                        return false;
                    }

                    break;
                }
                case eInventorySlot.HorseArmor:
                {
                    if ((eInventorySlot) item.Item_Type is not eInventorySlot.HorseArmor)
                    {
                        m_player.Out.SendMessage($"You can't put {item.GetName(0, true)} in your active horse armor slot!", eChatType.CT_System, eChatLoc.CL_SystemWindow);
                        return false;
                    }

                    break;
                }
                case eInventorySlot.Horse:
                {
                    if ((eInventorySlot) item.Item_Type is not eInventorySlot.Horse)
                    {
                        m_player.Out.SendMessage($"You can't put {item.GetName(0, true)} in your active mount slot!", eChatType.CT_System, eChatLoc.CL_SystemWindow);
                        return false;
                    }

                    break;
                }
                case eInventorySlot.RightHandWeapon:
                {
                    if ((eObjectType) item.Object_Type is eObjectType.Shield ||
                        ((eInventorySlot) item.Item_Type is not eInventorySlot.RightHandWeapon and not eInventorySlot.LeftHandWeapon))
                    {
                        m_player.Out.SendMessage($"{item.GetName(0, true)} can't go there!", eChatType.CT_System, eChatLoc.CL_SystemWindow);
                        return false;
                    }
                    else if (!m_player.HasAbilityToUseItem(item.Template))
                    {
                        m_player.Out.SendMessage("You have no skill in using this weapon type!", eChatType.CT_System, eChatLoc.CL_SystemWindow);
                        return false;
                    }

                    break;
                }
                case eInventorySlot.TwoHandWeapon:
                {
                    // an instrument goes in the ranged slot only (owner 2026-11-16)
                    if ((eObjectType) item.Object_Type is eObjectType.Instrument)
                    {
                        m_player.Out.SendMessage($"{item.GetName(0, true)} goes in your ranged slot.", eChatType.CT_System, eChatLoc.CL_SystemWindow);
                        return false;
                    }
                    if ((eObjectType) item.Object_Type is eObjectType.Shield ||
                        ((eInventorySlot) item.Item_Type is not eInventorySlot.RightHandWeapon and not eInventorySlot.LeftHandWeapon and not eInventorySlot.TwoHandWeapon && (eObjectType) item.Object_Type is not eObjectType.Instrument))
                    {
                        m_player.Out.SendMessage($"{item.GetName(0, true)} can't go there!", eChatType.CT_System, eChatLoc.CL_SystemWindow);
                        return false;
                    }
                    else if (!m_player.HasAbilityToUseItem(item.Template))
                    {
                        m_player.Out.SendMessage("You have no skill in using this weapon type!", eChatType.CT_System, eChatLoc.CL_SystemWindow);
                        return false;
                    }

                    break;
                }
                case eInventorySlot.LeftHandWeapon:
                {
                    // Anything one-handed that goes in the main hand goes in the left too, for those who fight with two
                    // (owner 2026-12-04: "some daggers that can be equipped in the left hand, and others that can't ...
                    // anything that is one handed and equippable in the main hand should also be equippable in the left
                    // hand" - it went by each item's own left-hand mark). A shield is still the left hand's alone.
                    bool leftHandItem = (eInventorySlot) item.Item_Type == slot;
                    bool oneHanded = (eInventorySlot) item.Item_Type is eInventorySlot.RightHandWeapon &&
                                     (eObjectType) item.Object_Type is not eObjectType.Shield;
                    if (!(leftHandItem || oneHanded) ||
                        ((eObjectType) item.Object_Type is not eObjectType.Shield && !m_player.attackComponent.CanUseLefthandedWeapon))
                    {
                        m_player.Out.SendMessage($"{item.GetName(0, true)} can't go there!", eChatType.CT_System, eChatLoc.CL_SystemWindow);
                        return false;
                    }
                    else if (!m_player.HasAbilityToUseItem(item.Template))
                    {
                        m_player.Out.SendMessage("You have no skill in using this weapon type!", eChatType.CT_System, eChatLoc.CL_SystemWindow);
                        return false;
                    }

                    break;
                }
                case eInventorySlot.DistanceWeapon:
                {
                    if ((eInventorySlot) item.Item_Type != slot && (eObjectType) item.Object_Type is not eObjectType.Instrument)
                    {
                        m_player.Out.SendMessage($"{item.GetName(0, true)} can't go there!", eChatType.CT_System, eChatLoc.CL_SystemWindow);
                        return false;
                    }
                    else if (!m_player.HasAbilityToUseItem(item.Template))
                    {
                        m_player.Out.SendMessage("You have no skill in using this weapon type!", eChatType.CT_System, eChatLoc.CL_SystemWindow);
                        return false;
                    }

                    break;
                }
                case eInventorySlot.HeadArmor:
                case eInventorySlot.HandsArmor:
                case eInventorySlot.FeetArmor:
                case eInventorySlot.TorsoArmor:
                case eInventorySlot.LegsArmor:
                case eInventorySlot.ArmsArmor:
                {
                    if ((eInventorySlot) item.Item_Type != slot)
                    {
                        m_player.Out.SendMessage($"{item.GetName(0, true)} can't go there!", eChatType.CT_System, eChatLoc.CL_SystemWindow);
                        return false;
                    }
                    else if (!m_player.HasAbilityToUseItem(item.Template))
                    {
                        m_player.Out.SendMessage("You have no skill in wearing this armor type!", eChatType.CT_System, eChatLoc.CL_SystemWindow);
                        return false;
                    }

                    break;
                }
                case eInventorySlot.Jewelry:
                case eInventorySlot.Cloak:
                case eInventorySlot.Neck:
                case eInventorySlot.Waist:
                {
                    if ((eInventorySlot) item.Item_Type != slot)
                    {
                        m_player.Out.SendMessage($"{item.GetName(0, true)} can't go there!", eChatType.CT_System, eChatLoc.CL_SystemWindow);
                        return false;
                    }

                    break;
                }
                case eInventorySlot.LeftBracer:
                case eInventorySlot.RightBracer:
                {
                    if (item.Item_Type is not Slot.RIGHTWRIST and not Slot.LEFTWRIST)
                    {
                        m_player.Out.SendMessage($"{item.GetName(0, true)} can't go there!", eChatType.CT_System, eChatLoc.CL_SystemWindow);
                        return false;
                    }

                    break;
                }
                case eInventorySlot.LeftRing:
                case eInventorySlot.RightRing:
                {
                    if (item.Item_Type is not Slot.LEFTRING and not Slot.RIGHTRING)
                    {
                        m_player.Out.SendMessage($"{item.GetName(0, true)} can't go there!", eChatType.CT_System, eChatLoc.CL_SystemWindow);
                        return false;
                    }

                    break;
                }
                case eInventorySlot.FirstQuiver:
                case eInventorySlot.SecondQuiver:
                case eInventorySlot.ThirdQuiver:
                case eInventorySlot.FourthQuiver:
                {
                    if ((eObjectType) item.Object_Type is not eObjectType.Arrow and not eObjectType.Bolt)
                    {
                        m_player.Out.SendMessage($"You can't put your {item.Name} in your quiver!", eChatType.CT_System, eChatLoc.CL_SystemWindow);
                        return false;
                    }

                    break;
                }
            }

            return true;
        }

        #endregion Move Item

        #region Combine/Exchange/Stack Items

        /// <summary>
        /// Combine 2 items together if possible
        /// </summary>
        /// <param name="fromItem">First Item</param>
        /// <param name="toItem">Second Item</param>
        /// <returns>true if items combined successfully</returns>
        protected override bool CombineItems(DbInventoryItem fromItem, DbInventoryItem toItem)
        {
            if (toItem == null || !Backpack.IsBackpack(fromItem.SlotPosition))
                return false;

            if (fromItem is IGameInventoryItem gameInventoryItem && gameInventoryItem.Combine(m_player, toItem))
                return true;

            //Is the fromItem a dye or dyepack?
            //TODO shouldn't be done with model check
            switch (fromItem.Model)
            {
                case 229:
                case 494:
                case 495:
                case 538:
                    return DyeItem(fromItem, toItem);
            }

            return false;
        }

        /// <summary>
        /// Stack an item with another one
        /// </summary>
        /// <param name="fromSlot">First SlotPosition</param>
        /// <param name="toSlot">Second SlotPosition</param>
        /// <param name="itemCount">How many items to move</param>
        /// <returns>true if items stacked successfully</returns>
        protected override bool StackItems(eInventorySlot fromSlot, eInventorySlot toSlot, int itemCount)
        {
            m_items.TryGetValue(fromSlot, out DbInventoryItem fromItem);
            m_items.TryGetValue(toSlot, out DbInventoryItem toItem);

            if (toSlot is
                (> eInventorySlot.HorseArmor and < eInventorySlot.FirstQuiver) or
                (> eInventorySlot.FourthQuiver and < eInventorySlot.FirstBackpack))
            {
                return false;
            }

            if (itemCount == 0)
                itemCount = fromItem.Count > 0 ? fromItem.Count : 1;

            if (toItem != null && toItem.IsStackable && toItem.Name.Equals(fromItem.Name))
            {
                if (fromItem.Count + toItem.Count > fromItem.MaxCount)
                {
                    fromItem.Count -= toItem.MaxCount - toItem.Count;
                    toItem.Count = toItem.MaxCount;
                }
                else
                {
                    toItem.Count += fromItem.Count;
                    RemoveItem(fromItem);
                }

                return true;
            }

            if (toItem != null || fromItem.Count <= itemCount)
                return false;

            DbInventoryItem newItem = fromItem.Clone() as DbInventoryItem;
            m_items[toSlot] = newItem;
            newItem.Count = itemCount;
            newItem.SlotPosition = (int) toSlot;
            fromItem.Count -= itemCount;
            newItem.AllowAdd = fromItem.Template.AllowAdd;
            return true;
        }

        /// <summary>
        /// Exchange one item position with another one
        /// </summary>
        /// <param name="fromSlot">First SlotPosition</param>
        /// <param name="toSlot">Second SlotPosition</param>
        /// <returns>true if items exchanged successfully</returns>
        protected override bool SwapItems(eInventorySlot fromSlot, eInventorySlot toSlot)
        {
            m_items.TryGetValue(fromSlot, out DbInventoryItem fromItem);
            m_items.TryGetValue(toSlot, out DbInventoryItem toItem);

            bool fromSlotEquipped = IsEquippedSlot(fromSlot);
            bool toSlotEquipped = IsEquippedSlot(toSlot);

            if (!base.SwapItems(fromSlot, toSlot) || fromSlotEquipped == toSlotEquipped)
                return false;

            if (toItem != null)
            {
                if (toSlotEquipped)
                    m_player.OnItemUnequipped(toItem, toSlot);
                else
                    m_player.OnItemEquipped(toItem, toSlot);
            }

            if (fromItem != null)
            {
                if (fromSlotEquipped)
                    m_player.OnItemUnequipped(fromItem, fromSlot);
                else
                    m_player.OnItemEquipped(fromItem, fromSlot);
            }

            return true;
        }

        /// <summary>
        /// Checks if slot is equipped on player
        /// </summary>
        /// <param name="slot">The slot to check</param>
        /// <returns>true if slot is one of equipment slots and should add magical bonuses</returns>
        public virtual bool IsEquippedSlot(eInventorySlot slot)
        {
            // skip weapons. only active weapons should fire equip event, done in player.SwitchWeapon
            if (slot > eInventorySlot.DistanceWeapon || slot < eInventorySlot.RightHandWeapon)
            {
                foreach (eInventorySlot staticSlot in EQUIP_SLOTS)
                {
                    if (slot == staticSlot)
                        return true;
                }

                return false;
            }

            switch (slot)
            {
                case eInventorySlot.RightHandWeapon:
                    return (m_player.VisibleActiveWeaponSlots & 0x0F) == 0x00;

                case eInventorySlot.LeftHandWeapon:
                    return (m_player.VisibleActiveWeaponSlots & 0xF0) == 0x10;

                case eInventorySlot.TwoHandWeapon:
                    return (m_player.VisibleActiveWeaponSlots & 0x0F) == 0x02;

                case eInventorySlot.DistanceWeapon:
                    return (m_player.VisibleActiveWeaponSlots & 0x0F) == 0x03;
            }

            return false;
        }

        #endregion Combine/Exchange/Stack Items

        #region Encumberance

        private int _inventoryWeight;
        protected bool _requiresInventoryWeightUpdate = true; // Must be set to true every time something happens in the player's inventory.
        public override int InventoryWeight => _inventoryWeight;

        public override bool UpdateInventoryWeight()
        {
            int newInventoryWeight = 0;

            lock (Lock)
            {
                foreach (var pair in m_items)
                {
                    if (IsValidSlot(pair.Key))
                        newInventoryWeight += pair.Value.Weight;
                }

                newInventoryWeight /= 10;

                if (_inventoryWeight != newInventoryWeight)
                {
                    _inventoryWeight = newInventoryWeight;
                    return true;
                }
            }

            return false;

            static bool IsValidSlot(eInventorySlot slot)
            {
                return slot is
                    (>= eInventorySlot.FirstBackpack and <= eInventorySlot.LastBackpack) or
                    (>= eInventorySlot.FirstBackpackExtra and <= eInventorySlot.LastBackpackExtra) or
                    (>= eInventorySlot.MinEquipable and <= eInventorySlot.MaxEquipable);
            }
        }

        #endregion

        #region Dyes

        protected virtual bool DyeItem(DbInventoryItem dye, DbInventoryItem objectToDye)
        {
            if (DOL.GS.Quests.Hibernia.SluaghbinderEpicArmor.IsSetItem(objectToDye))
            {
                m_player?.Out.SendMessage(DOL.GS.Quests.Hibernia.SluaghbinderEpicArmor.DyeRefusal, eChatType.CT_System, eChatLoc.CL_SystemWindow);
                return false;
            }

            bool canApply = false;
            //TODO should not be tested via model

            int itemObjType = objectToDye.Object_Type;
            int itemItemType = objectToDye.Item_Type;

            switch (dye.Model)
            {
                case 229: //Dyes
                    if (itemObjType == 32) //Cloth
                    {
                        canApply = true;
                    }
                    if (itemObjType == 41 && itemItemType == 26) // magical cloaks
                    {
                        canApply = true;
                    }
                    if (itemObjType == 41 && itemItemType == 8) // horse barding
                    {
                        canApply = true;
                    }

                    break;
                case 494: //Dye pack
                    if (itemObjType == 33) //Leather
                    {
                        canApply = true;
                    }
                    break;
                case 495: //Dye pack
                    if ((itemObjType == 42) // Shield
                        || (itemObjType == 34) // Studded
                        || (itemObjType == 35) // Chain
                        || (itemObjType == 36) // Plate
                        || (itemObjType == 37) // Reinforced
                        || (itemObjType == 38) // Scale
                        || (itemObjType == 45) // Instrument
                        || ((itemObjType == 41) && (itemItemType == 7))) // horse saddle
                    {
                        canApply = true;
                    }
                    break;
                case 538: //Dye pot
                    if (itemObjType >= 1 && itemObjType <= 26)
                    {
                        canApply = true;
                    }
                    break;
            }

            if (canApply)
            {
                objectToDye.Color = dye.Color;
                objectToDye.Emblem = 0;
                RemoveCountFromStack(dye, 1);
                InventoryLogging.LogInventoryAction(m_player, "(dye)", eInventoryActionType.Other, dye.Template);
            }

            return canApply;
        }

        #endregion

        #region UpdateChangedSlots

        /// <summary>
        /// Updates changed slots, inventory is already locked.
        /// Inventory must be locked before invoking this method.
        /// </summary>
        protected override void UpdateChangedSlots()
        {
            bool currency = false;
            var tagged = new List<(int, DbInventoryItem)>();
            lock (Lock)
            {
                m_player.Out.SendInventorySlotsUpdate(m_changedSlots);
                foreach (eInventorySlot s in m_changedSlots)        // what kind of thing each is, for the new client's icons
                    tagged.Add(((int) s, m_items.TryGetValue(s, out DbInventoryItem ti) ? ti : null));
                foreach (eInventorySlot s in m_changedSlots)        // a currency come into the backpack: to the wallet
                    if (Backpack.IsBackpack(s) && m_items.TryGetValue(s, out DbInventoryItem it) &&
                        PlayerWallet.IsCurrency(it?.Id_nb))
                        currency = true;
            }

            UpdateInventoryWeight();
            m_player.UpdateEncumbrance();
            base.UpdateChangedSlots();
            if (currency)
                PlayerWallet.ScheduleSweep(m_player);
            ItemTags.SendChanged(m_player, tagged);
        }

        #endregion
    }
}
